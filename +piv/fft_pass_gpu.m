function [vector, vector2, correlation_map, planes] = fft_pass_gpu(A, B, big, p)
%FFT_PASS_GPU One pass of piv.piv_FFTmulti on the graphics card.
%   [vector, vector2, correlation_map, planes] = piv.fft_pass_gpu(A, B, big, p)
%   Same calculation as in piv.piv_FFTmulti: deform image 2, correlate all windows, find the peaks.
%
%   A, B   images with margin (gpuArray)
%   big    piv.enlarge_image(B), or [] for linear interpolation
%   p      struct:
%     ia, step, ny, nx        window size, step, number of windows
%     first_y, first_x        first pixel of the first window in A
%     u, v                    displacement for the deformation, one more vector at every side ([] in pass 1)
%     do_pad, repeat, mask_auto, limit_peak_search_area, subpixfinder   settings of piv.piv_FFTmulti
%     first_pass, last_pass, want_planes   true / false
%     masked                  true for masked vectors
%
%   vector, vector2   displacement of the first and second peak (second peak and correlation_map: last pass only)
%   planes            correlation matrices of all windows (want_planes only)
ia = p.ia;
N = p.ny * p.nx;
type = underlyingType(A);
h = size(A, 1);
centre = floor(ia/2) + 1;

%% image 2 at the positions of the windows
if isempty(p.u)
    qy = p.first_y : p.first_y + (p.ny-1)*p.step + ia - 1;
    qx = p.first_x : p.first_x + (p.nx-1)*p.step + ia - 1;
    [QX, QY] = meshgrid(qx, qy);
else
    ty = gpuArray(single((0 : (p.ny+1)*p.step - 1)' / p.step + 1)); % positions in the vector grid
    tx = gpuArray(single((0 : (p.nx+1)*p.step - 1) / p.step + 1));
    [TX, TY] = meshgrid(tx, ty);
    QX = interp2(gpuArray(single(p.u)), TX, TY, 'linear') + gpuArray(single(p.first_x + (0:numel(tx)-1)));
    QY = interp2(gpuArray(single(p.v)), TX, TY, 'linear') + gpuArray(single(p.first_y + (0:numel(ty)-1)'));
end
shift = [0 0];
if p.repeat % repeated correlation: 4 more correlations with shifted windows
    ms = round(p.step / 4);
    shift = [0 0; ms -ms; ms ms; -ms -ms; -ms ms]; % y, x
end
ns = size(shift, 1);
b_all = cell(1, ns);
for s = 1:ns
    if isempty(p.u)
        b_all{s} = B(qy + shift(s, 1), qx + shift(s, 2));
    elseif isempty(big)
        b_all{s} = interp2(B, QX + shift(s, 2), QY + shift(s, 1), 'linear');
    else
        b_all{s} = piv.sample_enlarged(big, size(B), QX + shift(s, 2), QY + shift(s, 1));
    end
end

%% weights for the correlation matrix
weight = [];
if p.first_pass
    if p.mask_auto == 1 % no autocorrelation: weaken the 3 x 3 points in the centre
        g = fspecial('gaussian', 3, 1.5);
        weight = ones(ia);
        weight(centre + (-1:1), centre + (-1:1)) = 1 - g / g(2, 2);
    end
elseif p.limit_peak_search_area == 1 && floor(ia/3) >= 3 % the peak must be near the centre
    r = floor(ia/3);
    if p.mask_auto == 1, r = 4; end
    weight = zeros(ia);
    weight(centre + (-r:r), centre + (-r:r)) = fspecial('disk', r);
    weight = weight / max(weight(:));
end
if ~isempty(weight), weight = gpuArray(cast(weight(:), type)); end
[gx, gy] = meshgrid(1:ia, 1:ia);
gx = gpuArray(cast(gx(:), type)); gy = gpuArray(cast(gy(:), type));
border = gx == 1 | gx == ia | gy == 1 | gy == ia;

%% correlation
M = ia;
if p.do_pad, M = 2 * ia; end % linear correlation: zeros around the windows
order = mod((0:ia-1) - floor(ia/2), M) + 1; % displacement 0 is in the centre
inside = gpuArray(int32(reshape((0:ia-1)' + (0:ia-1) * h, [], 1)));
start_a = p.first_y + (0:p.ny-1)' * p.step + (p.first_x - 1 + (0:p.nx-1) * p.step) * h;
inside_b = gpuArray(int32(reshape((0:ia-1)' + (0:ia-1) * size(b_all{1}, 1), [], 1)));
start_b = 1 + (0:p.ny-1)' * p.step + (0:p.nx-1) * p.step * size(b_all{1}, 1);
start_a = gpuArray(int32(reshape(start_a, 1, [])));
start_b = gpuArray(int32(reshape(start_b, 1, [])));
masked = gpuArray(reshape(p.masked, 1, []));
batch = max(1, floor(2.5e7 / M^2)); % so many windows at once (needs about 1 GB)
if strcmp(type, 'double'), batch = max(1, floor(batch / 2)); end
vector = nan(2, N, 'like', A);
vector2 = vector;
correlation_map = zeros(1, N, 'like', A);
planes = [];
if p.want_planes, planes = zeros(ia, ia, N, type); end
for o = 0:batch:N-1
    k = o + 1 : min(o + batch, N);
    n = numel(k);
    C = 1;
    for s = 1:ns
        a = reshape(A(inside + start_a(k) + int32(shift(s, 1) + shift(s, 2) * h)), ia, ia, n);
        b = reshape(b_all{s}(inside_b + start_b(k)), ia, ia, n);
        if (s == 1 && p.last_pass) || p.do_pad
            a0 = a - mean(a, [1 2]);
            b0 = b - mean(b, [1 2]);
        end
        if s == 1 && p.last_pass
            correlation_map(k) = reshape(sum(a0 .* b0, [1 2]) ./ sqrt(sum(a0 .* a0, [1 2]) .* sum(b0 .* b0, [1 2])), 1, []);
        end
        if p.do_pad
            c = real(ifft2(conj(fft2(a0, M, M)) .* fft2(b0, M, M)));
        else
            c = real(ifft2(conj(fft2(a)) .* fft2(b)));
        end
        C = C .* c(order, order, :);
    end
    C = reshape(C, ia^2, n);
    S = C;
    if ~isempty(weight)
        if p.first_pass
            S = C .* weight;
        else
            S = C .* weight + mean(C, 1) .* (1 - weight);
        end
    end
    S = rescale_0_255(S);
    S(:, masked(k)) = 0;
    [top, i] = max(S, [], 1);
    [x, y, sigma] = fit_peak(S, i, ia, centre, p.subpixfinder);
    bad = ~(top > 0); % masked, or no result
    x(bad) = NaN;
    y(bad) = NaN;
    vector(:, k) = [x; y];
    if p.last_pass % second peak: remove the first one, then search again
        F = S;
        if ~p.first_pass
            F = rescale_0_255(C); % without the limited search area
            F(:, masked(k)) = 0;
        end
        sigma(~(isfinite(sigma) & sigma > 0)) = floor(ia/2 - 1) / 3;
        T = F .* (1 - exp(-((gx - gx(i)').^2 + (gy - gy(i)').^2) ./ (2 * sigma.^2)));
        if ~p.first_pass, T(border, :) = 0; end
        [top, i] = max(T, [], 1);
        [x, y] = fit_peak(F, i, ia, centre, p.subpixfinder);
        bad = bad | ~(top > 0);
        x(bad) = NaN;
        y(bad) = NaN;
        vector2(:, k) = [x; y];
    end
    if p.want_planes
        if ~p.first_pass
            S = rescale_0_255(C);
            S(:, masked(k)) = 0;
        end
        planes(:, :, k) = gather(reshape(S, ia, ia, n));
    end
end
correlation_map(masked) = 0;
vector = to_grid(vector, p);
vector2 = to_grid(vector2, p);
correlation_map = reshape(gather(correlation_map), p.ny, p.nx);
end

function out = to_grid(v, p)
out = single(permute(reshape(gather(v), 2, p.ny, p.nx), [2 3 1]));
end

function S = rescale_0_255(S)
lowest = min(S, [], 1);
S = (S - lowest) ./ (max(S, [], 1) - lowest) * 255;
end

function [x, y, sigma] = fit_peak(F, i, ia, centre, method)
% Gauss fit around the points i (one in every column of F). Peaks at the edge of the matrix: NaN
n = size(F, 2);
row = mod(i - 1, ia) + 1;
col = floor((i - 1) / ia) + 1;
bad = row < 2 | row > ia - 1 | col < 2 | col > ia - 1;
row(bad) = 2;
col(bad) = 2;
L = cell(3, 3); % logarithm of the 3 x 3 points: L{y, x}
for a = 1:3
    for b = 1:3
        L{a, b} = log(F(row + a - 2 + (col + b - 3) * ia + (0:n-1) * ia^2));
    end
end
if method == 2 % 2D Gauss, Nobach & Honkanen (2005), Experiments in Fluids 38: 511-515
    c10 = 0; c01 = 0; c11 = 0; c20 = 0; c02 = 0;
    for a = -1:1
        for b = -1:1
            c10 = c10 + b * L{a+2, b+2} / 6;
            c01 = c01 + a * L{a+2, b+2} / 6;
            c11 = c11 + a*b * L{a+2, b+2} / 4;
            c20 = c20 + (3*b^2 - 2) * L{a+2, b+2} / 6;
            c02 = c02 + (3*a^2 - 2) * L{a+2, b+2} / 6;
        end
    end
    dx = (c11 .* c01 - 2 * c10 .* c02) ./ (4 * c20 .* c02 - c11.^2);
    dy = (c11 .* c10 - 2 * c01 .* c20) ./ (4 * c20 .* c02 - c11.^2);
    sigma = max(width(-1 ./ (2 * c20)), width(-1 ./ (2 * c02)));
else % Gauss 2x3-point
    cy = 2 * L{1, 2} - 4 * L{2, 2} + 2 * L{3, 2};
    cx = 2 * L{2, 1} - 4 * L{2, 2} + 2 * L{2, 3};
    dy = (L{1, 2} - L{3, 2}) ./ cy;
    dx = (L{2, 1} - L{2, 3}) ./ cx;
    sigma = width(-2 ./ cy);
end
x = col + dx - centre;
y = row + dy - centre;
x(bad | x > ia/2) = NaN;
y(bad | y > ia/2) = NaN;
sigma(bad) = NaN;
end

function s = width(square)
s = sqrt(max(square, 0));
end
