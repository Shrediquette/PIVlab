function [x, y, u, v, typevector, correlation_map, u2, v2] = piv_rust(image1, image2, opts)
%PIV_RUST piv.piv_FFTmulti, calculated by the Rust version (piv_rust_mex, see build_mex.m).
%   [x, y, u, v, typevector, correlation_map, u2, v2] = piv_rust(image1, image2, Name=value)
%   image1, image2   uint8, uint16, single or double. Several pairs at once: h x w x number of pairs
%   windows          window size of every pass (8, 16, 32, 64, 128; graphics card: up to 64)
%   step             vector spacing of the first pass
%   spline           1: accurate interpolation in the last pass (PIVlab default), 0: linear
%   gpu              1: graphics card (Vulkan)
%   threads          processor threads
%   prepare          1: pre-process the images first (auto contrast and CLAHE, only uint8)
%   u, v ...         several pairs: third dimension = pair
%   Not possible: masks, ROI, repeated correlation, uncertainty.
arguments
    image1
    image2
    opts.windows = [64 32 16]
    opts.step = [] % [] = half of the first window
    opts.spline = 1
    opts.gpu = 0
    opts.threads = maxNumCompThreads
    opts.prepare = 0
end
if isempty(opts.step), opts.step = opts.windows(1) / 2; end
r = piv_rust_mex(image1, image2, double(opts.windows), double(opts.step), double(opts.spline), double(opts.gpu), double(opts.threads), double(opts.prepare));
x = r(:,:,1,1);
y = r(:,:,2,1);
u = reshape(r(:,:,3,:), size(r, 1), size(r, 2), []);
v = reshape(r(:,:,4,:), size(r, 1), size(r, 2), []);
typevector = ones(size(x), 'single');
correlation_map = reshape(r(:,:,5,:), size(r, 1), size(r, 2), []);
u2 = reshape(r(:,:,6,:), size(r, 1), size(r, 2), []);
v2 = reshape(r(:,:,7,:), size(r, 1), size(r, 2), []);
end
