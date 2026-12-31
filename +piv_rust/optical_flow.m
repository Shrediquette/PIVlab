function [u, v] = optical_flow(A, B, valid, row, col, M, s)
%OPTICAL_FLOW Rust version of the optical flow, called by wOFV.analyze.
%   [u, v] = piv_rust.optical_flow(A, B, valid, row, col, M, s)
%   A, B       images, grey values 0 ... 1
%   valid      1 = image, 0 = masked
%   row, col   first pixel of every patch
%   M          size of the patches [px]
%   s          settings: eta, levels, median, use_gpu
patches = [row(:)'; col(:)'];
use_gpu = double(s.use_gpu == 1 && piv_rust.gpu_available);
r = piv_rust.rust_mex('optical flow', single(A), single(B), single(valid), patches, [M s.eta s.levels s.median], maxNumCompThreads, use_gpu);
v = double(r(:,:,1));
u = double(r(:,:,2));
end
