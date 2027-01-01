function [r, discarded] = run(algorithm, opts, ia, step, options)
%RUN Start a Rust algorithm. Used by piv_rust.piv_FFTmulti and piv_rust.piv_FFTlsm.
%   [r, discarded] = piv_rust.run(algorithm, opts, ia, step, options)
%   algorithm   'fft' or 'lsm'
%   opts        inputs of these functions (image1, image2, mask_inpt, roi_inpt, use_gpu: 2 = graphics card, large images in parts)
%   ia, step    window size of every pass, step of the first pass
%   options     see rust_piv/src/mex.rs
%   r           results, ny x nx x number of layers. Layer 1 and 2: x and y in the whole image
%   discarded   vectors that were discarded after the first pass [%]
A = opts.image1(:, :, 1);
B = opts.image2(:, :, 1);
masked = opts.mask_inpt > 0;
xroi = 0; yroi = 0;
if ~isempty(opts.roi_inpt)
    roi = opts.roi_inpt;
    A = A(roi(2):roi(2)+roi(4), roi(1):roi(1)+roi(3));
    B = B(roi(2):roi(2)+roi(4), roi(1):roi(1)+roi(3));
    if ~isempty(masked)
        masked = masked(roi(2):roi(2)+roi(4), roi(1):roi(1)+roi(3));
    end
    xroi = roi(1) - 1;
    yroi = roi(2) - 1;
end
min_size = ia(1);
if numel(ia) > 1, min_size = ia(1) + step; end
if size(A, 1) < min_size || size(A, 2) < min_size
    error('PIVlab:areaTooSmall', ['The analysed image area (%d x %d px) is too small for an interrogation area of %d px ' ...
        '(at least %d x %d px are needed). Use a smaller interrogation area or a larger ROI.'], ...
        size(A, 2), size(A, 1), ia(1), min_size, min_size);
end
use_gpu = double(opts.use_gpu >= 1 && piv_rust.gpu_available);
if use_gpu && (opts.use_gpu == 2 || on_a_worker) % large images in parts: several workers fit into the memory of the card
    use_gpu = 2;
end
[r, discarded] = piv_rust.rust_mex(algorithm, A, B, masked, ia, step, double(options), maxNumCompThreads, use_gpu);
r(:, :, 1) = r(:, :, 1) + xroi;
r(:, :, 2) = r(:, :, 2) + yroi;
end

function yes = on_a_worker
persistent worker
if isempty(worker)
    worker = false;
    try
        worker = ~isempty(getCurrentTask);
    catch % no Parallel Computing Toolbox
    end
end
yes = worker;
end
