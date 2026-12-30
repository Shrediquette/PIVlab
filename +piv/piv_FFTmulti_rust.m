function [xtable, ytable, utable, vtable, typevector, correlation_map, correlation_matrices, all_xy_tables, utable2, vtable2, uncertainty_map] = piv_FFTmulti_rust(opts)
%PIV_FFTMULTI_RUST Same calculation as piv.piv_FFTmulti, but much faster.
%   Inputs and outputs: see piv.piv_FFTmulti. use_gpu = 1 works with all graphics cards that support Vulkan
%   (see piv.rust_gpu_available), and does not need the Parallel Computing Toolbox. If the graphics card fails, the
%   error has the identifier PIVlab:graphicsCard.
%   The calculation is done by the MEX file piv.rust_mex, written in Rust (source code: rust_piv, built with
%   rust_piv/build_rust_mex.m). If it does not run on this computer, or if it does not have one of the options
%   (see piv.rust_fft_possible), piv.piv_FFTmulti is used.
arguments
    opts.image1
    opts.image2
    opts.interrogationarea
    opts.step = []
    opts.subpixfinder = 1
    opts.mask_inpt = []
    opts.roi_inpt = []
    opts.passes = 1
    opts.int2 = []
    opts.int3 = []
    opts.int4 = []
    opts.imdeform = '*linear'
    opts.imdeform_last_pass = '*spline'
    opts.repeat = 0
    opts.mask_auto = 0
    opts.do_linear_correlation = 0
    opts.do_correlation_matrices = 0
    opts.repeat_last_pass = 0
    opts.delta_diff_min = 0.025
    opts.limit_peak_search_area = 1
    opts.compute_uncertainty = 0
    opts.use_gpu = 0              % 1: calculate on the graphics card (without a suitable one: processor)
    opts.show_warnings = 1
end
if isempty(opts.step), opts.step = opts.interrogationarea / 2; end
if isempty(opts.int2), opts.int2 = opts.interrogationarea / 2; end
if isempty(opts.int3), opts.int3 = opts.int2 / 2; end
if isempty(opts.int4), opts.int4 = opts.int3 / 2; end
[possible, ia] = piv.rust_fft_possible(opts);
if ~possible
    settings = namedargs2cell(opts);
    [xtable, ytable, utable, vtable, typevector, correlation_map, correlation_matrices, all_xy_tables, utable2, vtable2, uncertainty_map] = ...
        piv.piv_FFTmulti(settings{:});
    return
end

options = [strcmp(opts.imdeform, '*spline'), strcmp(opts.imdeform_last_pass, '*spline'), opts.do_linear_correlation == 1, ...
    opts.repeat == 1, opts.repeat_last_pass == 1, opts.delta_diff_min, opts.mask_auto == 1, opts.limit_peak_search_area == 1, opts.subpixfinder == 2];
[r, discarded] = piv.run_rust('fft', opts, ia, double(opts.step), options);
if opts.passes > 1 && discarded > 33 && opts.show_warnings
    level = 'Problematic';
    if discarded >= 75, level = 'Very bad'; end
    if discarded >= 95, level = 'Catastrophic'; end
    disp(['WARNING: ' level ' image data, interpass-validation discarded ' num2str(round(discarded)) '% of the vectors in pass nr. 2!'])
    disp(['Try increasing the Pass 1 interrogation area size to ' num2str(ia(1)*2) ' pixels, a smaller time delay, more light, or more seeding.'])
end
xtable = r(:, :, 1);
ytable = r(:, :, 2);
utable = r(:, :, 3);
vtable = r(:, :, 4);
typevector = r(:, :, 5);
correlation_map = r(:, :, 6);
utable2 = r(:, :, 7);
vtable2 = r(:, :, 8);
correlation_matrices = [];
all_xy_tables = cell(opts.passes, 2);
uncertainty_map = [];
end
