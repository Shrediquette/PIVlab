function [x, y, u, v, typevector, correlation_map, u2, v2, error_map, window_map] = piv_FFTlsm_rust(opts)
%PIV_FFTLSM_RUST Same calculation as piv.piv_FFTlsm, but much faster.
%   Inputs and outputs: see piv.piv_FFTlsm. use_gpu = 1 works with all graphics cards that support Vulkan
%   (see piv.rust_gpu_available), and does not need the Parallel Computing Toolbox. If the graphics card fails, the
%   error has the identifier PIVlab:graphicsCard.
%   The calculation is done by the MEX file piv.lsm_mex, written in Rust (source code: rust_piv, built with
%   rust_piv/build_lsm_mex.m). If it does not run on this computer (see piv.rust_available), piv.piv_FFTlsm is used.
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
    opts.use_gpu = 0              % 1: calculate on the graphics card (without a suitable one: processor)
end
%% settings of the passes
ia = double(opts.interrogationarea);
step = double(opts.step);
if isempty(step), step = ia / 2; end
next = {opts.int2, opts.int3, opts.int4};
for p = 2:opts.passes
    if isempty(next{p-1})
        ia(p) = round(ia(p-1) / 4) * 2;
    else
        ia(p) = round(double(next{p-1}) / 2) * 2;
    end
end
% odd window sizes are only possible in MATLAB
if ~piv.rust_available || any(mod(ia, 2) ~= 0) || mod(step, 1) ~= 0 || min(ia) < 4
    settings = namedargs2cell(opts);
    [x, y, u, v, typevector, correlation_map, u2, v2, error_map, window_map] = piv.piv_FFTlsm(settings{:});
    return
end

%% region of interest and mask
A = opts.image1(:, :, 1);
B = opts.image2(:, :, 1);
masked = opts.mask_inpt > 0;
xroi = 0; yroi = 0;
if ~isempty(opts.roi_inpt)
    r = opts.roi_inpt;
    A = A(r(2):r(2)+r(4), r(1):r(1)+r(3));
    B = B(r(2):r(2)+r(4), r(1):r(1)+r(3));
    if ~isempty(masked)
        masked = masked(r(2):r(2)+r(4), r(1):r(1)+r(3));
    end
    xroi = r(1) - 1;
    yroi = r(2) - 1;
end
min_size = ia(1);
if opts.passes > 1, min_size = ia(1) + step; end
if size(A, 1) < min_size || size(A, 2) < min_size
    error('PIVlab:areaTooSmall', ['The analysed image area (%d x %d px) is too small for an interrogation area of %d px ' ...
        '(at least %d x %d px are needed). Use a smaller interrogation area or a larger ROI.'], ...
        size(A, 2), size(A, 1), ia(1), min_size, min_size);
end

%% calculation
use_gpu = double(opts.use_gpu == 1 && piv.rust_gpu_available);
[r, discarded] = piv.lsm_mex(A, B, masked, ia, step, double(opts.mask_auto), double(opts.matching_passes), maxNumCompThreads, use_gpu);
if opts.passes > 1 && discarded > 33
    level = 'Problematic';
    if discarded >= 75, level = 'Very bad'; end
    if discarded >= 95, level = 'Catastrophic'; end
    disp(['WARNING: ' level ' image data, the validation discarded ' num2str(round(discarded)) '% of the vectors after pass 1!'])
    disp(['Try increasing the Pass 1 interrogation area size to ' num2str(ia(1)*2) ' pixels, a smaller time delay, more light, or more seeding.'])
end
x = r(:, :, 1) + xroi;
y = r(:, :, 2) + yroi;
u = r(:, :, 3);
v = r(:, :, 4);
typevector = r(:, :, 5);
correlation_map = r(:, :, 6);
u2 = r(:, :, 7);
v2 = r(:, :, 8);
error_map = r(:, :, 9);
window_map = double(r(:, :, 10));
end
