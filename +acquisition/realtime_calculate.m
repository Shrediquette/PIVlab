function r = realtime_calculate(A, B, binning, use_gpu, bits, min_correlation)
%REALTIME_CALCULATE Displacement of one image pair during the PIV preview (fast settings).
%   r = acquisition.realtime_calculate(A, B, binning, use_gpu, bits)
%   r = acquisition.realtime_calculate(A, B, binning, use_gpu, bits, min_correlation)
%   min_correlation   vectors with a smaller correlation coefficient are not valid (0 ... 1, only without binning):
%                     for images with large areas without structure (webcam)
%   A, B      camera images (uint8 or uint16, not scaled)
%   binning   1, 2 or 4: the mean of binning x binning pixels is analysed (acquisition.realtime_binning)
%   use_gpu   1: calculate on the graphics card, if there is a suitable one (piv.gpu_available)
%   bits      bit depth of the camera images
%
%   r         struct:
%     x, y, u, v    positions and displacements in pixels of the camera image; NaN = no valid vector
%     valid         share of the valid vectors (0 ... 1)
%     window        interrogation areas in pixels of the binned image, e.g. [64 32]
%     binning       as the input
%     use_gpu       1: calculated on the graphics card
%     duration      calculation time in s
%   No access to the PIVlab window: runs on a background worker (acquisition.realtime_piv).
started = tic;
if nargin < 6
    min_correlation = 0;
end
use_gpu = double(use_gpu == 1 && piv.gpu_available);
if use_gpu
    try
        r = calculate(gpuArray(A), gpuArray(B), binning, 1, bits, min_correlation);
    catch ME
        if ~startsWith(ME.identifier, 'parallel:gpu')
            rethrow(ME)
        end
        use_gpu = 0; % e.g. not enough memory on the graphics card
    end
end
if ~use_gpu
    r = calculate(A, B, binning, 0, bits, min_correlation);
end
r.binning = binning;
r.use_gpu = use_gpu;
r.duration = toc(started);
end

function r = calculate(A, B, binning, use_gpu, bits, min_correlation)
A = bin_image(A, binning);
B = bin_image(B, binning);
% two passes find larger displacements and are more accurate; binned images reach far enough with one pass
r.window = 32;
if binning == 1 && min(size(A)) >= 128
    r.window = [64 32];
end
grey_values = 2^bits / 256; % 1 for 8 bit
dark = std(A(:)) < 0.5 * grey_values || std(B(:)) < 0.5 * grey_values;
if dark % no particles, e.g. a dark image: nothing to correlate
    [h, w] = size(A);
    [r.x, r.y] = meshgrid(single(17:16:w-15), single(17:16:h-15));
    r.u = nan(size(r.x), 'single');
    r.v = r.u;
else
    A = equalise_contrast(A, 3 * grey_values);
    B = equalise_contrast(B, 3 * grey_values);
    [r.x, r.y, u, v, ~, correlation] = piv.piv_FFTmulti('image1', A, 'image2', B, 'interrogationarea', r.window(1), ...
        'step', r.window(1)/2, 'passes', numel(r.window), 'int2', 32, 'use_gpu', use_gpu, 'show_warnings', 0);
    if min_correlation > 0 && numel(r.window) > 1 % the first pass moves the images: high coefficient = same structure
        correlation(isnan(correlation)) = 0; % no structure at all
        [u, v] = postproc.PIVlab_correlation_filter(u, v, min_correlation, correlation);
    end
    empty = no_structure(A, r.x, r.y) | no_structure(B, r.x, r.y);
    u(empty) = NaN;
    v(empty) = NaN;
    [r.u, r.v] = postproc.PIVlab_postproc('u', u, 'v', v, 'do_local_median', 1, 'neigh_thresh', 3);
end
r.valid = mean(~isnan(r.u(:)));
% pixels of the camera image; the first interrogation area starts at pixel 1 with every binning
r.x = (r.x - 1) * binning + 1;
r.y = (r.y - 1) * binning + 1;
r.u = r.u * binning;
r.v = r.v * binning;
end

function out = bin_image(in, b)
% mean of b x b pixels (remaining rows and columns are left out), class single
h = floor(size(in, 1) / b) * b;
w = floor(size(in, 2) / b) * b;
out = 0;
for i = 1:b
    for j = 1:b
        out = out + single(in(i:b:h, j:b:w));
    end
end
out = out / b^2;
end

function out = equalise_contrast(in, noise)
% (image - local mean) / local standard deviation, in 31 x 31 pixels: fast replacement for CLAHE
if isgpuarray(in)
    k = ones(31, 1, 'single') / 31;
    [h, w] = size(in);
    share = conv(ones(h, 1, 'like', in), k, 'same') * conv(ones(w, 1, 'like', in), k, 'same')'; % < 1 at the image borders
    m = conv2(k, k, in, 'same') ./ share;
    s = conv2(k, k, in.^2, 'same') ./ share;
else
    m = imboxfilt(in, 31);
    s = imboxfilt(in.^2, 31);
end
out = (in - m) ./ (sqrt(max(s - m.^2, 0)) + noise);
out = min(max(out, -1), 4);
out(abs(out) < 0.001) = 0; % constant grey value: rounding errors of the graphics card would be correlated
end

function empty = no_structure(image, x, y)
% true: constant grey value in the interrogation area (32 x 32 pixels) around x, y, e.g. a dark area without noise
k = ones(32, 1, 'single') / 32;
energy = gather(conv2(k, k, image.^2, 'same'));
position = sub2ind(size(energy), min(round(y), size(energy, 1)), min(round(x), size(energy, 2)));
empty = energy(position) < 0.0004; % camera noise of 1 grey value: about 0.1
end
