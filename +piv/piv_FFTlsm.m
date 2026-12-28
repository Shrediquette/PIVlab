function [x, y, u, v, typevector, correlation_map, u2, v2, error_map, window_map] = piv_FFTlsm(opts)
%PIV_FFTLSM FFT multi-pass PIV, followed by adaptive least squares matching.
%   1. Normal FFT passes with deformation of the whole image (as in piv_FFTmulti).
%   2. Least squares matching: image 2 is deformed with the result of the FFT passes, so that only small displacements
%      remain. These are measured by comparing the grey values: displacement and its linear change inside the
%      window are fitted to both images, no correlation is needed. This is done with
%      several window sizes (0.75, 1 and 1.5 x the last FFT window, at least 16 px), and every vector uses the
%      size with the smallest expected error
%      (see choose_window). This step is done matching_passes times.
%   The vector positions are the same as in piv_FFTmulti.
%
%   correlation_map  correlation coefficient of the images after the deformation, in the chosen window
%   u2, v2           second correlation peak of the last FFT pass
%   error_map        expected error of every vector [px]
%   window_map       chosen window size [px], 0 = the matching failed, the vector comes from the FFT passes
arguments
    opts.image1
    opts.image2
    opts.interrogationarea
    opts.step = []
    opts.mask_inpt = []
    opts.roi_inpt = []
    opts.passes = 1
    opts.int2 = []
    opts.int3 = []
    opts.int4 = []
    opts.mask_auto = 0            % 1: suppress the autocorrelation peak in the first pass
    opts.matching_passes = 2
    opts.use_gpu = 0              % 1: calculate on the graphics card (Parallel Computing Toolbox)
end
%% settings of the passes
ia = opts.interrogationarea;
step = opts.step;
if isempty(step), step = ia / 2; end
next = {opts.int2, opts.int3, opts.int4};
for p = 2:opts.passes
    if isempty(next{p-1})
        ia(p) = round(ia(p-1) / 4) * 2;
    else
        ia(p) = round(next{p-1} / 2) * 2;
    end
    step(p) = ia(p) / 2;
end
ia = double(ia);
step = double(step);

%% region of interest and mask
A = opts.image1(:, :, 1);
B = opts.image2(:, :, 1);
masked = opts.mask_inpt;
if isempty(masked), masked = false(size(A)); end
xroi = 0; yroi = 0;
if ~isempty(opts.roi_inpt)
    r = opts.roi_inpt;
    A = A(r(2):r(2)+r(4), r(1):r(1)+r(3));
    B = B(r(2):r(2)+r(4), r(1):r(1)+r(3));
    masked = masked(r(2):r(2)+r(4), r(1):r(1)+r(3));
    xroi = r(1) - 1;
    yroi = r(2) - 1;
end
masked = masked > 0;
min_size = ia(1);
if opts.passes > 1, min_size = ia(1) + step(1); end
if size(A, 1) < min_size || size(A, 2) < min_size
    error('PIVlab:areaTooSmall', ['The analysed image area (%d x %d px) is too small for an interrogation area of %d px ' ...
        '(at least %d x %d px are needed). Use a smaller interrogation area or a larger ROI.'], ...
        size(A, 2), size(A, 1), ia(1), min_size, min_size);
end
if opts.use_gpu && ~piv.gpu_available
    opts.use_gpu = 0; % no supported graphics card: same result with the processor
end
warning_state = warning('off', 'all');
constant_areas = piv.constant_areas(A, min(ia)) || piv.constant_areas(B, min(ia)); % areas with only one grey value: no vectors
A = im2single(A);
B = im2single(B);
[h, w] = size(A);
if opts.use_gpu
    A = gpuArray(A);
    B = gpuArray(B);
end

%% FFT passes
big = piv.enlarge_image(B); % for the last FFT pass and the matching
for p = 1:opts.passes
    last = p == opts.passes;
    [first_x, nx] = window_starts(w, ia(1), ia(p), step(p));
    [first_y, ny] = window_starts(h, ia(1), ia(p), step(p));
    xv_new = first_x + (0:nx-1) * step(p) + ia(p)/2 - 0.5; % centre of the windows
    yv_new = (first_y + (0:ny-1) * step(p) + ia(p)/2 - 0.5)';
    px = first_x : first_x + (nx-1)*step(p) + ia(p) - 1;   % pixels that are used
    py = (first_y : first_y + (ny-1)*step(p) + ia(p) - 1)';
    if p == 1
        u = zeros(ny, nx, 'single');
        v = u;
        b = B(py, px);
    else
        [u, v, discarded] = clean_vectors(u, v);
        if p == 2, warn_bad_images(discarded, ia(1)); end
        k = [1 2 1]' * [1 2 1] / 16; % light smoothing of the start values
        u = imfilter(u, k, 'replicate');
        v = imfilter(v, k, 'replicate');
        [U, V] = dense_field(xv, yv, u, v, px, py, opts.use_gpu);
        u = to_new_grid(xv, yv, u, xv_new, yv_new);
        v = to_new_grid(xv, yv, v, xv_new, yv_new);
        if last
            b = piv.sample_enlarged(big, size(B), px + U, py + V);
        else
            b = interp2(B, px + U, py + V, 'linear', 0);
        end
    end
    xv = xv_new;
    yv = yv_new;
    [du, dv, du2, dv2] = correlate(A(py, px), b, ia(p), step(p), ny, nx, p, last, opts.mask_auto, constant_areas);
    if last
        u2 = u + du2;
        v2 = v + dv2;
    end
    u = u + du;
    v = v + dv;
    out = masked(min(floor(yv) + 1, h), min(floor(xv) + 1, w));
    u(out) = NaN;
    v(out) = NaN;
end

%% least squares matching
xr = xv + 0.5; % the same vector positions as piv_FFTmulti
yr = yv + 0.5;
fft_u = u;     % for vectors that cannot be matched
fft_v = v;
% window sizes [px]. Larger windows would give less noise, but small details would get lost in noisy images
sizes = unique(max(2 * round([0.75 1 1.5] * ia(end) / 2), 16));
[u, v] = clean_vectors(u, v);
u = to_new_grid(xv, yv, u, xr, yr);
v = to_new_grid(xv, yv, v, xr, yr);
n_light = max(ia(end), 32); % window for the correction of uneven light
A = local_norm(A, n_light, constant_areas);
valid = []; % masked pixels do not count
if any(masked(:)), valid = cast(~masked, 'like', A); end
for p = 1:opts.matching_passes
    if p > 1, [u, v] = clean_vectors(u, v); end
    [U, V] = dense_field(xr, yr, u, v, 1:w, (1:h)', opts.use_gpu);
    b = piv.sample_enlarged(big, size(B), (1:w) + U, (1:h)' + V);
    b = local_norm(b, n_light, constant_areas);
    [u, v, error_map, window_map, correlation_map] = matching_pass(A, b, valid, u, v, xr, yr, sizes, step(end), p == opts.matching_passes);
end
% images do not fit to each other (no particles, only noise): keep the result of the FFT passes, so that the
% vector validation can find these vectors. A smooth interpolated vector would hide the problem.
fail = window_map == 0 | ~(correlation_map > 0.1);
window_map(fail) = 0;
error_map(fail) = NaN;
u(fail) = fft_u(fail);
v(fail) = fft_v(fail);

%% output
typevector = ones(ny, nx, 'single');
typevector(out) = 0;
u(out) = NaN; v(out) = NaN; u2(out) = NaN; v2(out) = NaN; error_map(out) = NaN;
correlation_map(out) = 0;
window_map(out) = 0;
x = single(repmat(xr + xroi, ny, 1));
y = single(repmat(yr + yroi, 1, nx));
warning(warning_state);
end

%% ------------------------------------------------------------------------------------------------
function [u, v, error_map, window_map, r] = matching_pass(A, B, valid, u0, v0, xr, yr, sizes, step, want_r)
% One pass of least squares matching. A, B: images after local_norm. u0, v0: displacement with which B was deformed
% valid: 1 = pixel counts, 0 = masked ([]: no mask). want_r: also calculate the correlation coefficient r
nw = numel(sizes);
ny = numel(yr); nx = numel(xr);
U = zeros(ny, nx, nw, 'single');
V = U; E = U; R = U;
Q = products(A, B, valid, want_r);
halved = false;
for k = 1:nw
    if sizes(k) >= 48 && ~halved % large windows: sums of 2 x 2 pixels are exact enough and much faster
        Q = halve(Q);
        halved = true;
    end
    [du, dv, var_uv, R(:, :, k)] = match(Q, xr, yr, sizes(k), 1 + halved, want_r);
    % averaged start field + correction. Without the average, the noise of the start field would stay in the result.
    U(:, :, k) = average(u0, sizes(k) / 4 / step) + du;
    V(:, :, k) = average(v0, sizes(k) / 4 / step) + dv;
    var_uv(~(hypot(du, dv) < 1)) = Inf; % the matching works only for small corrections
    E(:, :, k) = var_uv;
end
[pick, error_map] = choose_window(U, V, E, max(1, round(sizes(1) / step)), sizes(1) == 16);
u = nan(ny, nx, 'single'); v = u; r = zeros(ny, nx, 'single');
window_map = zeros(ny, nx);
for k = 1:nw
    t = pick == k;
    a = U(:, :, k); u(t) = a(t);
    a = V(:, :, k); v(t) = a(t);
    a = R(:, :, k); r(t) = a(t);
    window_map(t) = sizes(k);
end
end

function out = average(u, sigma)
% Average with the weight of the matching window. Applied twice (2 G - G*G), so that curved velocity
% profiles are not flattened.
n = 2 * ceil(3 * sigma) + 1;
g = imgaussfilt(u, sigma, 'FilterSize', n, 'Padding', 'replicate');
out = 2*g - imgaussfilt(g, sigma, 'FilterSize', n, 'Padding', 'replicate');
end

function [pick, error_map] = choose_window(U, V, E, n, very_small)
% Which window size is best for which vector? (0: none)
% Expected squared error = random part + systematic part.
%   Random part E: estimated by the matching from the image difference that remains (noise, lost
%   particles) and the image gradients (size, number and contrast of the particles). Smaller in large windows.
%   Systematic part: a large window averages over velocity differences. Measured as the squared
%   difference to the smallest window, averaged over n neighbours to every side, minus the difference
%   that the random part explains.
% very_small: the smallest window has only 16 px. It contains few particles, and when these move differently (e.g. when
%   the velocity changes over the depth of the light sheet), the estimated random error is too small. Therefore, its
%   squared random error counts twice, and this size is only used when it is clearly better.
[ny, nx, nw] = size(U);
safety = 1.5^2;     % the estimated random error is a little too small
E = E * safety;
if very_small, E(:, :, 1) = 2 * E(:, :, 1); end
ok = isfinite(E);
u_small = nan(ny, nx); v_small = u_small; e_small = u_small;
for k = nw:-1:1     % smallest window with a result
    t = ok(:, :, k);
    a = U(:, :, k); u_small(t) = a(t);
    a = V(:, :, k); v_small(t) = a(t);
    a = E(:, :, k); e_small(t) = a(t);
end
best = inf(ny, nx);
pick = zeros(ny, nx);
f = ones(2*n + 1);
for k = 1:nw
    t = ok(:, :, k);
    d = (U(:, :, k) - u_small).^2 + (V(:, :, k) - v_small).^2 - max(e_small - E(:, :, k), 0);
    d(~t) = 0;
    systematic = max(conv2(d, f, 'same') ./ max(conv2(double(t), f, 'same'), 1), 0);
    e = systematic + E(:, :, k);
    t = t & e < best;
    best(t) = e(t);
    pick(t) = k;
end
if very_small, best(pick == 1) = best(pick == 1) / 2; end % the factor 2 is only for the choice, not for the output
error_map = single(sqrt(best));
error_map(pick == 0) = NaN;
end

function Q = products(A, B, valid, want_r)
% Images that must be summed in every window for the least squares matching (3rd dimension):
% 1-3 products of the gradients, 4-5 gradient * difference, 6 difference^2,
% 7-9 for the correlation (only with want_r), the last one: valid pixels (only with a mask)
k = cast([1 -9 45 0 -45 9 -1] / 60, 'like', A); % derivative
M = (A + B) / 2;
Ix = conv2(M, k, 'same');
Iy = conv2(M, k', 'same');
D = A - B;
Q = cat(3, Ix.*Ix, Ix.*Iy, Iy.*Iy, Ix.*D, Iy.*D, D.*D);
if want_r, Q = cat(3, Q, A.*B, A.*A, B.*B); end
if ~isempty(valid), Q = cat(3, Q .* valid, valid); end
end

function Q = halve(Q)
[h, w, ~] = size(Q);
if mod(h, 2) == 1, Q(end+1, :, :) = 0; end
if mod(w, 2) == 1, Q(:, end+1, :) = 0; end
Q = Q(1:2:end, :, :) + Q(2:2:end, :, :);
Q = Q(:, 1:2:end, :) + Q(:, 2:2:end, :);
end

function [du, dv, var_uv, r] = match(P, xr, yr, N, bin, want_r)
% Least squares matching at the positions xr, yr. Gauss weight with sigma = N/4, cut at 0.75 N.
% Unknown: displacement [du dv] and its linear change in x and y = 6 unknowns per window.
% P: see products, every pixel of P is the sum of bin x bin image pixels
% var_uv: estimated variance of du + variance of dv, r: correlation coefficient
[H, W, np] = size(P);
[Y0, Y1, Y2] = weights(yr, N, H, bin, P);
[X0, X1, X2] = weights(xr, N, W, bin, P);
X0 = X0'; X1 = X1'; X2 = X2';
if np > 6 + 3 * want_r % with a mask
    area = max(Y0 * P(:, :, np) * X0, 1);
else
    area = sum(Y0, 2) * sum(X0, 1) * bin^2;
end
ny = numel(yr); nx = numel(xr);
n = ny * nx;
S = zeros(6, 6, n, 'like', P);
R = zeros(6, 1, n, 'like', P);
place = [1 1; 1 4; 4 4]; % where the three products belong in the 6 x 6 matrix
for i = 1:3
    Q = P(:, :, i);
    L0 = Y0 * Q; L1 = Y1 * Q; L2 = Y2 * Q;
    s = zeros(9, n, 'like', P);
    s(1, :) = reshape(L0 * X0, 1, n);
    s(2, :) = reshape(L0 * X1, 1, n);
    s(3, :) = reshape(L1 * X0, 1, n);
    s(4, :) = s(2, :);
    s(5, :) = reshape(L0 * X2, 1, n);
    s(6, :) = reshape(L1 * X1, 1, n);
    s(7, :) = s(3, :);
    s(8, :) = s(6, :);
    s(9, :) = reshape(L2 * X0, 1, n);
    s = reshape(s, 3, 3, n);
    a = place(i, 1); b = place(i, 2);
    S(a:a+2, b:b+2, :) = s;
    S(b:b+2, a:a+2, :) = s;
end
for i = 1:2
    Q = P(:, :, 3 + i);
    L0 = Y0 * Q;
    R(3*i-2, 1, :) = reshape(L0 * X0, 1, 1, n);
    R(3*i-1, 1, :) = reshape(L0 * X1, 1, 1, n);
    R(3*i, 1, :) = reshape((Y1 * Q) * X0, 1, 1, n);
end
S = S + 1e-5 * eye(6, 'like', P);
right = zeros(6, 3, n, 'like', P);
right(:, 1, :) = R;
right(1, 2, :) = 1;
right(4, 3, :) = 1;
Z = pagemldivide(S, right);
rest = reshape(Y0 * P(:, :, 6) * X0, 1, 1, n) - sum(Z(:, 1, :) .* R, 1); % squared image difference that remains
rest = max(rest, 0) ./ reshape(area, 1, 1, n);
du = gather(reshape(Z(1, 1, :), ny, nx));
dv = gather(reshape(Z(4, 1, :), ny, nx));
var_uv = gather(reshape(rest .* (Z(1, 2, :) + Z(4, 3, :)), ny, nx));
if want_r
    r = gather((Y0 * P(:, :, 7) * X0) ./ sqrt((Y0 * P(:, :, 8) * X0) .* (Y0 * P(:, :, 9) * X0)));
else
    r = zeros(ny, nx, 'single');
end
end

function [K0, K1, K2] = weights(c, N, len, bin, like)
t = ((1:len) * bin - (bin - 1)/2 - reshape(c, [], 1)) / N;
g = exp(-8 * t.^2) .* (abs(t) <= 0.75);
K0 = cast(g, 'like', like);
K1 = cast(g .* t, 'like', like);
K2 = cast(g .* t.^2, 'like', like);
end

function I = local_norm(I, N, constant_areas)
% subtract the local mean and divide by the local standard deviation (uneven light)
b = ones(N, 1, 'like', I) / N;
c = conv2(ones(size(I, 1), 1, 'like', I), b, 'same') * conv2(ones(1, size(I, 2), 'like', I), b', 'same');
m = conv2(b, b, I, 'same') ./ c;
s = conv2(b, b, I .* I, 'same') ./ c - m .* m;
I = (I - m) ./ sqrt(max(s, 1e-6));
if constant_areas
    I(abs(I) < 0.001) = 0; % only rounding errors
end
end

%% ------------------------------------------------------------------------------------------------
function [du, dv, du2, dv2] = correlate(A, B, ia, step, ny, nx, p, last, mask_auto, constant_areas)
% FFT cross-correlation of all windows, first (and second) peak with a 3-point Gauss fit
gpu = isa(A, 'gpuArray');
N = ny * nx;
h = size(A, 1);
batch = 200;
if gpu, batch = floor(2.5e7 / ia^2); end % a few hundred MB
inside = reshape((0:ia-1)' + (0:ia-1) * h, [], 1);                    % pixels of a window
first = reshape((0:ny-1)' * step + (0:nx-1) * step * h, 1, []) + 1;   % first pixel of all windows
wrap = [0:ceil(ia/2)-1, -floor(ia/2):-1];
[DX, DY] = meshgrid(wrap, wrap); % displacement that belongs to every point of the correlation plane
DX = DX(:); DY = DY(:);
edge = DX == min(wrap) | DX == max(wrap) | DY == min(wrap) | DY == max(wrap);
weight = piv.correlation_weight(ia, p == 1, mask_auto);
weight = reshape(ifftshift(single(weight)), [], 1);
if gpu
    inside = gpuArray(int32(inside)); first = gpuArray(int32(first));
    DX = gpuArray(single(DX)); DY = gpuArray(single(DY)); edge = gpuArray(edge);
    weight = gpuArray(weight);
end
du = zeros(N, 1, 'like', A); dv = du; du2 = nan(N, 1, 'like', A); dv2 = du2;
for o = 0:batch:N-1
    k = o + 1 : min(o + batch, N);
    n = numel(k);
    idx = inside + first(k);
    a = reshape(A(idx), ia, ia, n);
    b = reshape(B(idx), ia, ia, n);
    if constant_areas
        a = piv.clear_constant_windows(a, b);
    end
    C = reshape(real(ifft2(conj(fft2(a)) .* fft2(b))), ia^2, n);
    lowest = min(C, [], 1);
    if p == 1 && ~isempty(weight)
        C = lowest + (C - lowest) .* weight;
    end
    S = C;
    if p > 1 && ~isempty(weight)
        S = C .* weight + mean(C, 1) .* (1 - weight);
    end
    S = S - min(S, [], 1);
    [dx, dy, i, width2] = peak(S, DX, DY, ia);
    du(k) = dx;
    dv(k) = dy;
    if last % remove the first peak, then search again
        C = C - lowest;
        T = C .* (1 - exp(-((DX - DX(i)').^2 + (DY - DY(i)').^2) ./ (2 * width2)));
        T(edge, :) = 0;
        [dx, dy] = peak(T, DX, DY, ia, C);
        du2(k) = dx;
        dv2(k) = dy;
    end
end
du = reshape(gather(du), ny, nx); dv = reshape(gather(dv), ny, nx);
du2 = reshape(gather(du2), ny, nx); dv2 = reshape(gather(dv2), ny, nx);
end

function [dx, dy, i, width2] = peak(S, DX, DY, ia, F)
% Highest point of every column of S and 3-point Gauss fit in F (default: S)
if nargin < 5, F = S; end
n = size(S, 2);
[top, i] = max(S, [], 1);
row = mod(i - 1, ia); col = floor((i - 1) / ia); % neighbours, the plane is periodic
shift = (0:n-1) * ia^2;
f0 = log(F(i + shift));
f1 = log(F(mod(row - 1, ia) + col * ia + 1 + shift));
f2 = log(F(mod(row + 1, ia) + col * ia + 1 + shift));
f3 = log(F(row + mod(col - 1, ia) * ia + 1 + shift));
f4 = log(F(row + mod(col + 1, ia) * ia + 1 + shift));
cy = 2*f1 - 4*f0 + 2*f2;
cx = 2*f3 - 4*f0 + 2*f4;
dy = reshape((f1 - f2) ./ cy, [], 1) + reshape(DY(i), [], 1);
dx = reshape((f3 - f4) ./ cx, [], 1) + reshape(DX(i), [], 1);
bad = ~(abs(dx) < ia/2 - 1 & abs(dy) < ia/2 - 1) | reshape(top, [], 1) <= 0;
dx(bad) = NaN;
dy(bad) = NaN;
width2 = -2 ./ cy; % sigma^2 of the peak
width2(~(width2 > 0 & width2 < (ia/6)^2)) = (ia/6)^2;
end

%% ------------------------------------------------------------------------------------------------
function [u, v, discarded] = clean_vectors(u, v)
% Validation between the passes. As in piv_FFTmulti, but a vector stays if two of its eight neighbours
% are almost the same (0.5 px). Otherwise correct vectors at the peak of a velocity profile are
% removed, because most of their neighbours are slower.
known = ~isnan(u);
u0 = u; v0 = v;
[u, v] = postproc.PIVlab_postproc(u=u, v=v, valid_vel=[], do_stdev_check=1, stdthresh=8, do_local_median=1, neigh_thresh=5);
[ny, nx] = size(u0);
u_edge = nan(ny+2, nx+2); u_edge(2:end-1, 2:end-1) = u0;
v_edge = nan(ny+2, nx+2); v_edge(2:end-1, 2:end-1) = v0;
agree = zeros(ny, nx);
for dy = -1:1
    for dx = -1:1
        if dy ~= 0 || dx ~= 0
            d = hypot(u0 - u_edge((2:ny+1) + dy, (2:nx+1) + dx), v0 - v_edge((2:ny+1) + dy, (2:nx+1) + dx));
            agree = agree + (d < 0.5);
        end
    end
end
keep = isnan(u) & agree >= 2;
u(keep) = u0(keep);
v(keep) = v0(keep);
u(isnan(v)) = NaN;
v(isnan(u)) = NaN;
discarded = 100 * nnz(known & isnan(u)) / max(nnz(known), 1);
if all(isnan(u(:)))
    u(:) = 0;
    v(:) = 0;
elseif any(isnan(u(:)))
    u = single(misc.inpaint_nans(double(u), 4));
    v = single(misc.inpaint_nans(double(v), 4));
end
end

function warn_bad_images(discarded, ia)
if discarded > 33
    level = 'Problematic';
    if discarded >= 75, level = 'Very bad'; end
    if discarded >= 95, level = 'Catastrophic'; end
    disp(['WARNING: ' level ' image data, the validation discarded ' num2str(round(discarded)) '% of the vectors after pass 1!'])
    disp(['Try increasing the Pass 1 interrogation area size to ' num2str(ia*2) ' pixels, a smaller time delay, more light, or more seeding.'])
end
end

function [first, n] = window_starts(len, ia1, ia, step)
% first pixel of the first window and number of windows, the same as in piv_FFTmulti
maxi = step * floor(len / step) - (ia - 1);
n = floor((maxi - 1) / step) + 1;
shift = round((len + 2*ceil(ia1/2) - (maxi + ceil(ia1/2)) - (1 + ceil(ia1/2)) - 2*ceil(ia/2)) / 2);
first = 1 + max(shift, 0);
end

function out = to_new_grid(xv, yv, u, xn, yn)
if numel(xv) > 1 && numel(yv) > 1
    out = single(interp2(xv, yv, u, xn, yn, 'spline'));
else % only one row or column of vectors
    out = repmat(mean(u(:)), numel(yn), numel(xn));
end
end

function [U, V] = dense_field(xv, yv, u, v, px, py, gpu)
% displacement of every pixel, outside of the vector grid as at its edge
[ny, nx] = size(u);
qx = single(min(max(px, xv(1)), xv(end)));
qy = single(min(max(py, yv(1)), yv(end)));
if nx < 4 || ny < 4
    if nx == 1, u = [u u]; v = [v v]; xv = [xv xv+1]; end
    if ny == 1, u = [u; u]; v = [v; v]; yv = [yv; yv+1]; end
    U = interp2(xv, yv, u, qx, qy, 'linear');
    V = interp2(xv, yv, v, qx, qy, 'linear');
    if gpu, U = gpuArray(U); V = gpuArray(V); end
else
    qx = (qx - xv(1)) / (xv(2) - xv(1)) + 1;
    qy = (qy - yv(1)) / (yv(2) - yv(1)) + 1;
    if gpu
        [QX, QY] = meshgrid(gpuArray(qx), gpuArray(qy));
        U = interp2(gpuArray(u), QX, QY, 'cubic');
        V = interp2(gpuArray(v), QX, QY, 'cubic');
    else
        U = interp2(u, qx, qy, 'cubic');
        V = interp2(v, qx, qy, 'cubic');
    end
end
end
