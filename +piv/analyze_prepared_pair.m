function r = analyze_prepared_pair(image1, image2, mask_positions, s)
%ANALYZE_PREPARED_PAIR PIV analysis of one image pair that is already pre-processed (see piv.prepare_image).
%   r = piv.analyze_prepared_pair(image1, image2, mask_positions, s)
%   Second half of piv.analyze_pair, same inputs and outputs. piv.analyze_pairs uses it directly, because
%   there, the parallel workers have pre-processed the images.

if islogical(mask_positions) && isequal(size(mask_positions),size(image1(:,:,1)))
    converted_mask = mask_positions;
else
    if isempty(mask_positions)
        mask_positions = cell(0);
    end
    converted_mask=mask.convert_masks_to_binary(size(image1(:,:,1)),mask_positions);
end

u2=[]; v2=[]; umap=[];
correlation_matrices=[]; all_xy_tables=[];
switch s.algorithm
    case 'dcc'
        [x, y, u, v, typevector] = piv.piv_DCC (image1,image2,s.interrogationarea, s.step, s.subpixfinder, converted_mask, s.roirect);
        correlation_map=nan(size(x)); %no correlation coefficient in DCC (0 would be a very bad one: the correlation filter removed all vectors)
    case 'fft'
        settings = {'image1', image1, 'image2', image2, 'interrogationarea', s.interrogationarea, 'step', s.step, ...
            'subpixfinder', s.subpixfinder, 'mask_inpt', converted_mask, 'roi_inpt', s.roirect, ...
            'passes', s.passes, 'int2', s.int2, 'int3', s.int3, 'int4', s.int4, 'imdeform', s.imdeform, ...
            'repeat', s.repeat, 'mask_auto', s.mask_auto, 'do_linear_correlation', s.do_pad, ...
            'do_correlation_matrices', s.do_correlation_matrices, ...
            'repeat_last_pass', s.repeat_last_pass, 'delta_diff_min', s.delta_diff_min, ...
            'compute_uncertainty', s.compute_uncertainty};
        if piv.uses_rust(s)
            algorithm = @piv_rust.piv_FFTmulti;
        else
            algorithm = @piv.piv_FFTmulti;
        end
        [x, y, u, v, typevector,correlation_map,correlation_matrices,all_xy_tables,u2,v2,umap] = ...
            run_with_fallback(@(use_gpu) algorithm(settings{:}, 'use_gpu', use_gpu), s.use_gpu);
    case 'lsm'
        settings = {'image1', image1, 'image2', image2, 'interrogationarea', s.interrogationarea, 'step', s.step, ...
            'mask_inpt', converted_mask, 'roi_inpt', s.roirect, ...
            'passes', s.passes, 'int2', s.int2, 'int3', s.int3, 'int4', s.int4, 'mask_auto', s.mask_auto};
        if piv.uses_rust(s)
            algorithm = @piv_rust.piv_FFTlsm;
        else
            algorithm = @piv.piv_FFTlsm;
        end
        [x, y, u, v, typevector, correlation_map, u2, v2] = ...
            run_with_fallback(@(use_gpu) algorithm(settings{:}, 'use_gpu', use_gpu), s.use_gpu);
    case 'ofv'
        settings = s.ofv;
        settings.use_rust = piv.uses_rust(s);
        [x, y, u, v, typevector] = run_with_fallback(@(use_gpu) wOFV.analyze(image1, image2, converted_mask, s.roirect, ...
            setfield(settings, 'use_gpu', use_gpu)), s.use_gpu);
        correlation_map=nan(size(x)); %no correlation coefficient
    otherwise
        error('piv:analyze_pair:algorithm','Unknown algorithm "%s" (use ''fft'', ''lsm'', ''dcc'' or ''ofv'').', s.algorithm)
end
r = struct('x',x,'y',y,'u',u,'v',v,'typevector',typevector,'correlation_map',correlation_map, ...
    'u2',u2,'v2',v2,'umap',umap);
if s.do_correlation_matrices == 1 % correlation matrices of all passes and their grids (FFT only)
    r.correlation_matrices = correlation_matrices;
    r.all_xy_tables = all_xy_tables;
end
end

function varargout = run_with_fallback(algorithm, use_gpu)
% algorithm: function with the input use_gpu. If the graphics card fails (e.g. not enough memory), run it again on the processor.
warning_state = warning; % the PIV functions switch the warnings off while they run
try
    [varargout{1:nargout}] = algorithm(use_gpu);
catch ME
    warning(warning_state);
    if use_gpu ~= 1 || ~piv.graphics_card_failed(ME)
        rethrow(ME)
    end
    disp(['Graphics card: ' erase(ME.message, 'Graphics card: ') ' Using the processor for this image pair.'])
    [varargout{1:nargout}] = algorithm(0);
end
end
