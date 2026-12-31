function [x, y, u, v, typevector] = analyze(image1, image2, masked, roi, s)
%ANALYZE Wavelet-based optical flow: one displacement vector for every pixel.
%   [x, y, u, v, typevector] = wOFV.analyze(image1, image2, masked, roi, s)
%   image1, image2  images after the pre-processing
%   masked          logical image, true = masked. [] = no mask
%   roi             [x y width height], [] = whole image
%   s               settings struct:
%     smoothness    0 ... 100 (weight of the smoothness term, eta = 10^(smoothness/10 - 5))
%     levels        pyramid levels: larger displacements need more levels
%     median        size of the median filter between the pyramid levels, 0 = off
%     patch_size    64, 128, 256, ... px, [] = the largest patches that fit into the image
%     parallel      1 = patches on the workers of the parallel pool (if there is one)
%     use_gpu       1 = graphics card
%     use_rust      1 = Rust version, if it runs on this computer
%     show_progress 1 = progress bar of the PIVlab window
%   u, v            displacement [px], 0 where masked. typevector: 1 = vector, 0 = masked
%
%   The method is described in Jassal, G. R., Thielicke, W., Schmidt, B. E. (2025), "An Optical Flow Algorithm with
%   Automatic Parameter Adjustment for Fluid Velocimetry", Journal of Open Research Software 13, and in Schmidt, B. E.,
%   Sutton, J. A. (2019), Experiments in Fluids 60, 37:
%   The image is divided into overlapping square patches. In each patch, both images are moved towards each other until
%   they look the same (wOFV.solve_patch). The displacement is described by wavelets, it is found from coarse to fine.
if isempty(roi)
    roi = [1, 1, size(image1,2)-1, size(image1,1)-1];
end
rows = roi(2):roi(2)+roi(4)-1;
cols = roi(1):roi(1)+roi(3)-1;
A = im2double(image1(rows, cols, 1));
B = im2double(image2(rows, cols, 1));
if isempty(masked)
    valid = ones(size(A));
else
    valid = double(~masked(rows, cols));
end
[x, y] = meshgrid(cols, rows);
typevector = valid;
u = zeros(size(A));
v = zeros(size(A));

largest = min(2048, 2^floor(log2(min(size(A)))));
if largest < 64
    error('PIVlab:areaTooSmall', 'The optical flow needs an image area of at least 64 x 64 px. Use a larger ROI.');
end
M = largest;
if ~isempty(s.patch_size)
    M = min(max(s.patch_size, 64), largest);
end
if ~any(valid(:)) % everything is masked
    return
end
s.eta = 10^(s.smoothness*0.1 - 5);
s.levels = min(s.levels, log2(M) - 3); % at least 16 px in the coarsest level

%% Patches: only where there is something to analyse
row0 = patch_starts(find(any(valid, 2)), size(A,1), M);
col0 = patch_starts(find(any(valid, 1)), size(A,2), M);
[row0, col0] = ndgrid(row0, col0);
n = numel(row0);
if s.use_rust == 1 && piv_rust.available
    [u, v] = piv_rust.optical_flow(A, B, valid, row0, col0, M, s);
    u = u.*valid; % the median filter also changes masked pixels at the border of the mask
    v = v.*valid;
    return
end
patch = cell(1, n);
workers = 0;
if s.parallel == 1 && s.use_gpu ~= 1 && n > 1
    workers = misc.pivparpool('size');
end
if workers > 0
    PA = cell(1, n); PB = cell(1, n); PV = cell(1, n);
    for k = 1:n
        r = row0(k):row0(k)+M-1;
        c = col0(k):col0(k)+M-1;
        PA{k} = A(r,c); PB{k} = B(r,c); PV{k} = valid(r,c);
    end
    parfor (k = 1:n, workers)
        patch{k} = wOFV.solve_patch(PA{k}, PB{k}, PV{k}, s);
    end
else
    for k = 1:n
        r = row0(k):row0(k)+M-1;
        c = col0(k):col0(k)+M-1;
        if any(valid(r,c), 'all')
            patch{k} = wOFV.solve_patch(A(r,c), B(r,c), valid(r,c), s);
        else
            patch{k} = zeros(M, M, 2);
        end
        if s.show_progress == 1
            gui.update_progress(k/n*100);
        end
    end
end

%% Put the patches together: weighted mean, the weight decreases towards the border of a patch
w = max(wOFV.nuttall(M), 1e-4); % never 0: at the border of the image, there is only one patch
w = w*w';
total = zeros(size(A));
for k = 1:n
    r = row0(k):row0(k)+M-1;
    c = col0(k):col0(k)+M-1;
    v(r,c) = v(r,c) + patch{k}(:,:,1).*w;
    u(r,c) = u(r,c) + patch{k}(:,:,2).*w;
    total(r,c) = total(r,c) + w;
end
covered = total > 0;
u(covered) = u(covered)./total(covered).*valid(covered);
v(covered) = v(covered)./total(covered).*valid(covered);
end

function start = patch_starts(used, N, M)
% first pixel of the patches in one direction. They cover all used pixels and overlap by at least 15 % (34 px)
first = min(used);
last = max(used);
missing = M - (last - first + 1);
if missing > 0 % the used area is smaller than one patch
    first = min(max(first - floor(missing/2), 1), N - M + 1);
    last = first + M - 1;
end
len = last - first + 1;
if len == M
    start = first;
    return
end
n = ceil(len/M);
while n == 1 || (n*M - len)/(n - 1) < max(0.15*M, 34)
    n = n + 1;
end
start = first + round((0:n-1)*(len - M)/(n - 1));
end
