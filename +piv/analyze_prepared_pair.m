function r = analyze_prepared_pair(image1, image2, mask_positions, s)
%ANALYZE_PREPARED_PAIR PIV analysis of one image pair that is already pre-processed (see piv.prepare_image).
%   r = piv.analyze_prepared_pair(image1, image2, mask_positions, s)
%   Second half of piv.analyze_pair, same inputs and outputs. piv.analyze_pairs_gpu uses it directly, because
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
switch s.algorithm
    case 'dcc'
        [x, y, u, v, typevector] = piv.piv_DCC (image1,image2,s.interrogationarea, s.step, s.subpixfinder, converted_mask, s.roirect);
        correlation_map=zeros(size(x)); %no correlation coefficient in DCC.
        correlation_matrices=[]; all_xy_tables=[];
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
            run_with_fallback(algorithm, settings, s.use_gpu);
    case 'lsm'
        settings = {'image1', image1, 'image2', image2, 'interrogationarea', s.interrogationarea, 'step', s.step, ...
            'mask_inpt', converted_mask, 'roi_inpt', s.roirect, ...
            'passes', s.passes, 'int2', s.int2, 'int3', s.int3, 'int4', s.int4, 'mask_auto', s.mask_auto};
        if piv.uses_rust(s)
            algorithm = @piv_rust.piv_FFTlsm;
        else
            algorithm = @piv.piv_FFTlsm;
        end
        [x, y, u, v, typevector, correlation_map, u2, v2] = run_with_fallback(algorithm, settings, s.use_gpu);
        correlation_matrices=[]; all_xy_tables=[];
    case 'ofv'
        settings = s.ofv;
        settings.use_rust = piv.uses_rust(s);
        settings.use_gpu = s.use_gpu;
        try
            [x, y, u, v, typevector] = wOFV.analyze(image1, image2, converted_mask, s.roirect, settings);
        catch ME
            if ~graphics_card_failed(ME, s.use_gpu)
                rethrow(ME)
            end
            settings.use_gpu = 0;
            [x, y, u, v, typevector] = wOFV.analyze(image1, image2, converted_mask, s.roirect, settings);
        end
        correlation_map=zeros(size(x)); %no correlation coefficient
        correlation_matrices=[]; all_xy_tables=[];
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

function varargout = run_with_fallback(algorithm, settings, use_gpu)
% Run a PIV function. If the graphics card fails (e.g. not enough memory), run it again on the processor.
warning_state = warning; % the PIV functions switch the warnings off while they run
try
    [varargout{1:nargout}] = algorithm(settings{:}, 'use_gpu', use_gpu);
catch ME
    warning(warning_state);
    if ~graphics_card_failed(ME, use_gpu)
        rethrow(ME)
    end
    [varargout{1:nargout}] = algorithm(settings{:});
end
end

function failed = graphics_card_failed(ME, use_gpu)
% true: the error comes from the graphics card
failed = use_gpu == 1 && (startsWith(ME.identifier, 'parallel:gpu') || strcmp(ME.identifier, 'PIVlab:graphicsCard'));
if failed
    disp(['Graphics card: ' erase(ME.message, 'Graphics card: ') ' Using the processor for this image pair.'])
end
end
