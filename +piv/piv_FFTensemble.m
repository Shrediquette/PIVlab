function [xtable, ytable, utable, vtable, typevector, correlation_map] = piv_FFTensemble(opts)
%PIV_FFTENSEMBLE Ensemble correlation: one vector field for all image pairs together.
%   [x, y, u, v, typevector, correlation_map] = piv.piv_FFTensemble(filepath=..., interrogationarea=..., ...)
%   The correlations of all image pairs are added up before the peak is searched. Suitable for low seeding density
%   (e.g. microPIV). Multipass with window deformation as in piv.piv_FFTmulti.
%
%   typevector        0: masked in all image pairs, otherwise 1
%   correlation_map   mean correlation coefficient of the image pairs (without pairs in which the window is masked or
%                     has only one grey value)
%   All outputs are [] when the user cancels the analysis in the PIVlab window.
%
%   How it works:
%   - All images are read and pre-processed only once, and kept in the memory for the next passes. If they need more than
%     half of the free memory, the remaining images are prepared again in every pass (same result, but slower).
%   - The spectra (FFT) of all pairs are added up, and only the sum is transformed back to a correlation matrix. This
%     gives the same result as adding up the correlation matrices.
%   - Between the passes, the vectors are validated and smoothed as in piv.piv_FFTmulti, and later passes search the peak
%     only near the displacement of the previous pass. An ensemble of one pair gives the result of piv.piv_FFTmulti.
%   - Repeated correlation (repeat = 1) multiplies 5 correlation matrices per pair. Here every pair must be
%     transformed back, and the matrices are added up.
%   - use_rust = 1: image deformation and correlation in Rust (rust_piv/src/ensemble.rs), practically the same result but
%     faster. piv.uses_rust tells if this is possible.
%   - use_gpu = 1: image deformation and correlation on the graphics card. If the card fails (e.g. not enough memory),
%     the analysis starts again on the processor.
arguments
    opts.filepath                        % required: cell array of paths, or video reader object
    opts.interrogationarea               % required: window size of the first pass in pixels
    opts.autolimit          = 0          % 1: intensity limits of every image from stretchlim; 0: minintens / maxintens
    opts.minintens          = 0          % fixed intensity limits (0...1), used when autolimit is 0
    opts.maxintens          = 1
    opts.framenum           = []         % frame number in the file, for every image. [] = 1
    opts.framepart          = []         % [] = no crop; otherwise Nx2 matrix [row_start row_end] per image
    opts.video_frame_selection = []      % frames of the video. [] = filepath is a list of image files
    opts.bg_img_A           = []
    opts.bg_img_B           = []
    opts.clahe              = 1          % GUI default: CLAHE enabled
    opts.highp              = 0
    opts.intenscap          = 0
    opts.clahesize          = 64         % GUI default
    opts.highpsize          = 15         % GUI default
    opts.wienerwurst        = 0
    opts.wienerwurstsize    = 15         % GUI default
    opts.roi_inpt           = []
    opts.converted_mask     = {}         % one mask per image pair (true = masked)
    opts.step               = []         % default: interrogationarea/2
    opts.subpixfinder       = 1
    opts.passes             = 1
    opts.int2               = []         % default: interrogationarea/2
    opts.int3               = []         % default: int2/2
    opts.int4               = []         % default: int3/2
    opts.mask_auto          = 0
    opts.imdeform           = '*linear'  % interpolation of image 2 in the window deformation, passes before the last one
    opts.imdeform_last_pass = '*spline'  % the same in the last pass (more accurate, see piv_FFTmulti)
    opts.repeat             = 0
    opts.do_pad             = 0
    opts.use_gui            = []         % [] = use the PIVlab GUI if it is open, false = never touch the GUI
    opts.cam                = []         % camera undistortion (import.cam_settings); [] = from the GUI / none
    opts.verbose            = true       % false: no progress dots in the command window (without GUI)
    opts.use_rust           = 0          % 1: Rust version
    opts.use_gpu            = 0          % 1: graphics card (without Rust: Parallel Computing Toolbox, NVIDIA)
    opts.image_memory       = []         % memory for prepared images in bytes. [] = half of the free memory
end
if ~all(isfield(opts, {'filepath', 'interrogationarea'}))
    error('piv:piv_FFTensemble:MissingRequiredInputs', ...
        'filepath and interrogationarea must be provided as name-value arguments.')
end
if isempty(opts.step), opts.step = opts.interrogationarea / 2; end
if isempty(opts.int2), opts.int2 = opts.interrogationarea / 2; end
if isempty(opts.int3), opts.int3 = opts.int2 / 2; end
if isempty(opts.int4), opts.int4 = opts.int3 / 2; end
if isempty(opts.image_memory), opts.image_memory = free_memory / 2; end
opts.use_rust = opts.use_rust == 1;
if opts.use_rust % no supported graphics card: use the processor
    opts.use_gpu = opts.use_gpu == 1 && piv_rust.gpu_available;
else
    opts.use_gpu = opts.use_gpu == 1 && piv.gpu_available;
end

while true
    try
        [xtable, ytable, utable, vtable, typevector, correlation_map] = analyze(opts);
        give_memory_back(opts)
        return
    catch problem
        give_memory_back(opts)
        if opts.use_gpu && (startsWith(problem.identifier, 'parallel:gpu') || strcmp(problem.identifier, 'PIVlab:graphicsCard'))
            disp([problem.message ' Using the processor.'])
            opts.use_gpu = false;
        elseif opts.use_rust && strcmp(problem.identifier, 'PIVlab:rust_mex')
            disp([problem.message ' Using the MATLAB version.'])
            opts.use_rust = false;
            opts.use_gpu = false;
        else
            rethrow(problem)
        end
    end
end
end


function give_memory_back(opts)
if opts.use_rust
    piv_rust.rust_mex('ensemble stop');
end
end


function [xtable, ytable, utable, vtable, typevector, correlation_map] = analyze(opts)
% The complete analysis, on the processor or on the graphics card
xtable = []; ytable = []; utable = []; vtable = []; typevector = []; correlation_map = [];

tic % the PIVlab window shows the time (piv.ensemble_piv_analyze_all)
input = image_source(opts);
display = open_display(opts, input.pairs);
images = cell(input.pairs, 2); % prepared images
used_memory = 0;

for pass_nr = 1:opts.passes
    for pair = 1:input.pairs
        display = show_progress(display, pass_nr, pair);
        if display.cancel
            [xtable, ytable, utable, vtable, typevector, correlation_map] = deal([]);
            return
        end

        %% images of this pair: prepared before, or read and pre-processed now
        A = images{pair, 1};
        B = images{pair, 2};
        if isempty(A)
            A = prepared_image(input, 2*pair - 1);
            B = prepared_image(input, 2*pair);
            bytes = numel(A) * bytes_per_pixel(A) + numel(B) * bytes_per_pixel(B);
            if opts.passes > 1 && used_memory + bytes <= opts.image_memory
                images{pair, 1} = A;
                images{pair, 2} = B;
                used_memory = used_memory + bytes;
            end
        end

        %% windows of this pass, the same for all image pairs
        if pair == 1
            if pass_nr == 1
                image_size = size(A);
                check_image_size(image_size, opts);
                margin = ceil(opts.interrogationarea / 2); % around the images, for the displaced windows at the border
                p = prepare_pass(pass_nr, image_size, margin, opts, [], [], [], []);
            else
                p = prepare_pass(pass_nr, image_size, margin, opts, xtable, ytable, utable, vtable);
                show_vectors(display, p.x + input.xroi, p.y + input.yroi, p.u, p.v)
            end
            pairs_used = zeros(1, p.windows);                          % number of pairs in which the window is not masked
            if p.use_rust
                start_rust(p, margin)
            else
                total = on_card(zeros(p.total_size, p.total_type), p); % sum of all pairs: one column per window
                coefficients = on_card(zeros(1, p.windows), p);        % sum of the correlation coefficients
                coefficients_used = coefficients;
            end
        end
        if ~isequal(size(A), image_size) || ~isequal(size(B), image_size)
            error('PIVlab:imageSize', 'Image dimensions inconsistent! All images must have the same size.')
        end

        %% add the correlation of this pair
        valid = ~masked_windows(input, pair, p, margin);
        pairs_used = pairs_used + valid;
        if p.use_rust
            piv_rust.rust_mex('ensemble add', A, B, valid);
        else
            constant_areas = piv.constant_areas(A, p.ia) || piv.constant_areas(B, p.ia);
            lowest = double(min(A(:)));
            A = padarray(single(on_card(A, p)), [margin margin], lowest);
            B = padarray(single(on_card(B, p)), [margin margin], lowest);
            [total, coefficient] = add_pair(total, shifted_regions(A, p), deformed_regions(B, p), valid, constant_areas, p);
            if p.last_pass
                ok = isfinite(coefficient); % NaN: masked, or a window with only one grey value
                coefficients(ok) = coefficients(ok) + coefficient(ok);
                coefficients_used = coefficients_used + ok;
            end
        end

        if display.on && pass_nr == 1 && toc(display.last_vectors) > 2 % intermediate result
            if p.use_rust
                [u, v] = result_rust(p);
            else
                [u, v] = find_displacements(total, p);
            end
            show_vectors(display, p.x + input.xroi, p.y + input.yroi, u, v)
            display.last_vectors = tic;
        end
    end

    %% result of this pass
    if p.use_rust
        [u, v, correlation_map] = result_rust(p);
    else
        [u, v] = find_displacements(total, p);
        correlation_map = gather(reshape(coefficients ./ max(coefficients_used, 1), p.ny, p.nx));
    end
    xtable = p.x;
    ytable = p.y;
    utable = p.u + u;
    vtable = p.v + v;
end

xtable = xtable + input.xroi;
ytable = ytable + input.yroi;
typevector = ones(p.ny, p.nx);
typevector(pairs_used == 0) = 0;
end


%% ------------------------------------------------------------------------------------------------------------------
%% Images
%% ------------------------------------------------------------------------------------------------------------------

function input = image_source(opts)
% Everything that is needed to read and pre-process the images (import.read_frame, piv.prepare_image)
if isempty(opts.video_frame_selection) % list with image files
    amount = numel(opts.filepath);
    input.src = struct('filepath', {opts.filepath}, 'framenum', opts.framenum, 'framepart', opts.framepart);
    if isempty(opts.framenum)
        input.src.framenum = ones(amount, 1);
    end
    if isempty(opts.framepart)
        input.src.framepart = zeros(amount, 0); % no rows given: whole image
    end
else
    amount = numel(opts.video_frame_selection);
    input.src = struct('video_reader_object', opts.filepath, 'video_frame_selection', opts.video_frame_selection);
end
input.pairs = floor(amount / 2); % a single image at the end is not used
if input.pairs == 0
    error('PIVlab:noImagePairs', 'The ensemble correlation needs at least one image pair.')
end

% camera undistortion / rectification
input.cam = opts.cam;
if isempty(input.cam)
    input.cam = import.cam_settings();
    if (isempty(opts.use_gui) || opts.use_gui) && ~isempty(getappdata(0, 'hgui')) % PIVlab is open
        input.cam = import.cam_settings(FromGUI=true);
    end
end

input.bg = [];
if ~isempty(opts.bg_img_A) || ~isempty(opts.bg_img_B)
    input.bg = struct('A', opts.bg_img_A, 'B', opts.bg_img_B);
end

input.preproc = struct('autolimit', opts.autolimit, 'minintens', opts.minintens, 'maxintens', opts.maxintens, ...
    'roirect', opts.roi_inpt, 'clahe', opts.clahe, 'clahesize', opts.clahesize, 'highp', opts.highp, ...
    'highpsize', opts.highpsize, 'intenscap', opts.intenscap, 'wienerwurst', opts.wienerwurst, ...
    'wienerwurstsize', opts.wienerwurstsize);
input.masks = opts.converted_mask;
input.roi = opts.roi_inpt;
input.xroi = 0;
input.yroi = 0;
if ~isempty(input.roi) % pixel 1 of the cut-out is image pixel roi(1): image position = position in the cut-out + roi(1)-1
    input.xroi = input.roi(1) - 1;
    input.yroi = input.roi(2) - 1;
end
end


function img = prepared_image(input, nr)
% Read image nr, pre-process it and cut out the region of interest
img = piv.prepare_image(import.read_frame(input.src, nr, input.cam, input.bg), input.preproc);
img = cut_roi(img, input.roi);
end


function img = cut_roi(img, roi)
if ~isempty(roi)
    img = img(roi(2):roi(2)+roi(4), roi(1):roi(1)+roi(3));
end
end


function masked = masked_windows(input, pair, p, margin)
% true for every window with a masked centre (1 x number of windows)
masked = false(1, p.windows);
if numel(input.masks) >= pair && ~isempty(input.masks{pair})
    m = cut_roi(input.masks{pair}, input.roi);
    if ~isequal(size(m), p.image_size)
        error('PIVlab:imageSize', 'Image dimensions inconsistent! Masks and images must have the same size.')
    end
    m = padarray(m, [margin margin], 0);
    centre = round(p.ia/2 + 1) - 1; % from the first pixel of the window
    masked = reshape(m(p.first_y + centre, p.first_x + centre) ~= 0, 1, []);
end
end


function check_image_size(image_size, opts)
% The image area must hold one interrogation area, with several passes two vectors in each direction (interpolation
% between the passes)
min_size = opts.interrogationarea;
if opts.passes > 1
    min_size = opts.interrogationarea + opts.step;
end
if any(image_size < min_size)
    error('PIVlab:areaTooSmall', ['The analysed image area (%d x %d px) is too small for an interrogation area of %d px ' ...
        '(at least %d x %d px are needed). Use a smaller interrogation area or a larger ROI.'], ...
        image_size(2), image_size(1), opts.interrogationarea, min_size, min_size);
end
end


function bytes = bytes_per_pixel(img)
switch class(img)
    case {'uint8', 'int8', 'logical'}
        bytes = 1;
    case {'uint16', 'int16'}
        bytes = 2;
    case {'single', 'uint32', 'int32'}
        bytes = 4;
    otherwise
        bytes = 8;
end
end


function bytes = free_memory
% Free memory of the computer. MATLAB knows it only on Windows.
bytes = 4e9;
if ispc
    [~, computer_memory] = memory;
    bytes = computer_memory.PhysicalMemory.Available;
end
end


%% ------------------------------------------------------------------------------------------------------------------
%% Settings of a pass
%% ------------------------------------------------------------------------------------------------------------------

function p = prepare_pass(pass_nr, image_size, margin, opts, x_old, y_old, u_old, v_old)
% Position of the windows, image deformation, settings of the correlation. The same for all image pairs.
% x_old ... v_old: result of the previous pass
sizes = [opts.interrogationarea, round([opts.int2 opts.int3 opts.int4] / 2) * 2];
p.ia = double(sizes(pass_nr));
p.step = p.ia / 2;
if pass_nr == 1
    p.step = double(opts.step);
end
p.image_size = image_size;
p.last_pass = pass_nr == opts.passes;
p.repeat = opts.repeat == 1 && p.last_pass;
p.do_pad = opts.do_pad == 1 && p.last_pass;
p.subpixfinder = opts.subpixfinder;
p.use_rust = opts.use_rust;
p.use_gpu = opts.use_gpu;

%% first pixel of the windows, in the image with margin
first_y = window_positions(image_size(1), p.ia, p.step);
first_x = window_positions(image_size(2), p.ia, p.step);
p.ny = numel(first_y);
p.nx = numel(first_x);
p.windows = p.ny * p.nx;
p.x = repmat(first_x + p.ia/2, p.ny, 1);
p.y = repmat(first_y' + p.ia/2, 1, p.nx);
p.first_y = first_y + margin;
p.first_x = first_x + margin;

%% region = part of the images that is covered by the windows. Index of the pixels of a window = inside + start
p.region_y = p.first_y(1) : p.first_y(end) + p.ia - 1;
p.region_x = p.first_x(1) : p.first_x(end) + p.ia - 1;
rows = numel(p.region_y);
p.inside = reshape((0:p.ia-1)' + (0:p.ia-1) * rows, [], 1);
p.start = reshape(1 + (0:p.ny-1)' * p.step + (0:p.nx-1) * p.step * rows, 1, []);

%% displacement from the previous pass
p.u = zeros(p.ny, p.nx);
p.v = p.u;
p.deform = '';     % pass 1: no image deformation
p.map_x = [];
p.map_y = [];
if pass_nr > 1
    [u_old, v_old] = validate_and_smooth(u_old, v_old, p.last_pass);
    p.u = interp2(x_old, y_old, u_old, p.x, p.y, '*spline');
    p.v = interp2(x_old, y_old, v_old, p.x, p.y, '*spline');

    p.deform = opts.imdeform;
    if p.last_pass
        p.deform = opts.imdeform_last_pass;
    end
end

p.centre = floor(p.ia/2) + 1; % displacement 0
p.weight = search_weight(p.ia, p.centre, pass_nr, opts.mask_auto == 1);
p.limited = pass_nr > 1; % the weights limit the search area
if p.use_rust
    return % all other settings: rust_piv/src/ensemble.rs
end

if pass_nr > 1
    % displacement of every pixel of the region. One more vector at every side for the border regions
    X = p.x(1) + (-1:p.nx) * p.step;
    Y = p.y(1) + (-1:p.ny)' * p.step;
    x_pixel = X(1) : X(end)-1;
    y_pixel = (Y(1) : Y(end)-1)';
    p.map_x = interp2(X, Y, padarray(p.u, [1 1], 'replicate'), x_pixel, y_pixel, '*linear') + x_pixel + margin;
    p.map_y = interp2(X, Y, padarray(p.v, [1 1], 'replicate'), x_pixel, y_pixel, '*linear') + y_pixel + margin;
end

%% repeated correlation: 4 more correlations with shifted windows [y x]
p.shifts = [0 0];
if p.repeat
    ms = round(p.step / 4);
    p.shifts = [0 0; ms -ms; ms ms; -ms -ms; -ms ms];
end

%% correlation
p.fft_size = p.ia;
if p.do_pad
    p.fft_size = 2 * p.ia; % linear correlation: zeros around the windows
end
% The images are real numbers, so the second half of the spectrum contains no new information
p.half = floor(p.fft_size / 2) + 1;
p.order = mod((0:p.ia-1) - floor(p.ia/2), p.fft_size) + 1; % displacement 0 is in the centre
if p.repeat
    p.total_size = [p.ia^2, p.windows];
    p.total_type = 'double';
else
    p.total_size = [p.half * p.fft_size, p.windows];
    p.total_type = 'single';
end
% So many windows at once that they fit into the cache of the processor
p.batch = max(8, floor(1e5 / p.fft_size^2));
if p.use_gpu
    p.batch = max(8, floor(2e7 / p.fft_size^2)); % many at once: the card has many small processors
end

if p.use_gpu
    p.inside = gpuArray(int32(p.inside));
    p.start = gpuArray(int32(p.start));
    p.map_x = gpuArray(single(p.map_x));
    p.map_y = gpuArray(single(p.map_y));
    p.weight = gpuArray(single(p.weight));
end
end


function data = on_card(data, p)
% Copy to the memory of the graphics card, if it is used
if p.use_gpu && ~p.use_rust
    data = gpuArray(data);
end
end


function first = window_positions(image_length, ia, step)
% First pixel of the windows in one direction, centred in the image
last = step * floor(image_length / step) - (ia - 1);
amount = floor((last - 1) / step + 1);
shift = max(0, round((image_length - last - 2*ceil(ia/2) - 1) / 2));
first = 1 + shift + (0:amount-1) * step;
end


function [u, v] = validate_and_smooth(u, v, last_pass)
% Displacement for the image deformation: remove wrong vectors, fill the gaps, smooth
warning_state = warning('off', 'all');
[u, v] = postproc.PIVlab_postproc(u=u, v=v, valid_vel=[], do_stdev_check=1, stdthresh=8, ...
    do_local_median=1, neigh_thresh=5); % same thresholds as piv_FFTmulti
u = misc.inpaint_nans(u, 4);
v = misc.inpaint_nans(v, 4);
if last_pass
    u = misc.smoothn(u); % weaker smoothing for the last pass
    v = misc.smoothn(v);
else
    u = misc.smoothn(u, 4); % same as piv_FFTmulti
    v = misc.smoothn(v, 4);
end
warning(warning_state);
end


function weight = search_weight(ia, centre, pass_nr, mask_auto)
% Weights for the correlation matrix (one column), the same as in piv_FFTmulti. [] = no weights
weight = [];
if pass_nr == 1
    if ~mask_auto
        return
    end
    h = fspecial('gaussian', 3, 1.5);
    weight = ones(ia); % suppress displacement 0 (auto-correlation)
    weight(centre + (-1:1), centre + (-1:1)) = 1 - h / h(2,2);
elseif ia > 8 % only small changes of the displacement of the previous pass, it is more reliable (larger windows)
    r = floor(ia / 3);
    if mask_auto
        r = 4;
    end
    h = fspecial('disk', r);
    weight = zeros(ia);
    weight(centre + (-r:r), centre + (-r:r)) = h / max(h(:));
elseif mask_auto
    disp('All interrogation areas must be larger than 8 pixels for disabling auto correlation successfully.')
end
weight = weight(:);
end


%% ------------------------------------------------------------------------------------------------------------------
%% Rust version of the correlation, see rust_piv/src/ensemble.rs
%% ------------------------------------------------------------------------------------------------------------------

function start_rust(p, margin)
u = [];
v = [];
if ~isempty(p.deform)
    u = double(p.u);
    v = double(p.v);
end
layout = [p.ia, p.step, p.ny, p.nx, p.first_y(1), p.first_x(1), margin];
options = double([strcmp(p.deform, '*spline'), p.do_pad, p.repeat]);
piv_rust.rust_mex('ensemble start', layout, u, v, options, maxNumCompThreads, double(p.use_gpu));
end


function [u, v, coefficient] = result_rust(p)
r = double(piv_rust.rust_mex('ensemble result', single(p.weight), double(p.subpixfinder == 2)));
u = r(:,:,1);
v = r(:,:,2);
coefficient = r(:,:,3);
end


%% ------------------------------------------------------------------------------------------------------------------
%% Correlation
%% ------------------------------------------------------------------------------------------------------------------

function regions = shifted_regions(img, p)
% Part of the image that is covered by the windows, for every shift of the repeated correlation
regions = cell(1, size(p.shifts, 1));
for s = 1:numel(regions)
    regions{s} = img(p.region_y + p.shifts(s,1), p.region_x + p.shifts(s,2));
end
end


function deformed = deformed_regions(B, p)
% The same for image 2, at the displaced positions
if isempty(p.deform)
    deformed = shifted_regions(B, p);
    return
end
deformed = cell(1, size(p.shifts, 1));
enlarged = [];
if strcmp(p.deform, '*spline')
    enlarged = piv.enlarge_image(B); % as accurate as spline, but faster
end
for s = 1:numel(deformed)
    % positions outside of the image: value at its edge
    x = min(max(p.map_x + p.shifts(s,2), 1), size(B,2));
    y = min(max(p.map_y + p.shifts(s,1), 1), size(B,1));
    if isempty(enlarged)
        deformed{s} = interp2(B, x, y, p.deform(p.deform ~= '*'));
    else
        deformed{s} = piv.sample_enlarged(enlarged, size(B), x, y);
    end
end
end


function [total, coefficient] = add_pair(total, regions1, regions2, valid, constant_areas, p)
% Correlate all windows of an image pair and add the result to total.
% regions1, regions2: from shifted_regions and deformed_regions
% coefficient: correlation coefficient of every window (last pass only, otherwise NaN)
coefficient = on_card(NaN(1, p.windows), p);
for first = 1:p.batch:p.windows
    nr = first:min(first + p.batch - 1, p.windows);
    if ~all(valid(nr))
        nr = nr(valid(nr)); % masked windows are not added
        if isempty(nr)
            continue
        end
    end
    pixels = p.inside + p.start(nr);
    product = 1;
    for s = 1:numel(regions1)
        a = regions1{s}(pixels);
        b = regions2{s}(pixels);
        if p.last_pass && s == 1
            coefficient(nr) = correlation_coefficient(a, b);
        end
        spectrum = correlate(a, b, constant_areas, p);
        if p.repeat
            product = product .* double(to_matrix(spectrum, p)); % too large for single precision
        end
    end
    if p.repeat
        total(:,nr) = total(:,nr) + product;
    else
        total(:,nr) = total(:,nr) + spectrum;
    end
end
end


function spectrum = correlate(a, b, constant_areas, p)
% Spectrum of the correlation of the windows a and b (one window per column), first half only
if p.do_pad % subtract the mean value to avoid high frequencies at the border of the window
    a = a - mean(a, 1);
    b = b - mean(b, 1);
end
a = reshape(a, p.ia, p.ia, []);
b = reshape(b, p.ia, p.ia, []);
if constant_areas
    a = piv.clear_constant_windows(a, b);
end
a = fft2(a, p.fft_size, p.fft_size); % adds the zeros for the linear correlation
b = fft2(b, p.fft_size, p.fft_size);
spectrum = reshape(conj(a(1:p.half,:,:)) .* b(1:p.half,:,:), p.half * p.fft_size, []);
end


function matrix = to_matrix(spectrum, p)
% Correlation matrices (one per column) from the first half of the spectra
half = reshape(spectrum, p.half, p.fft_size, []);
rest = p.half+1 : p.fft_size;
full = [half; conj(half(p.fft_size - rest + 2, [1, p.fft_size:-1:2], :))];
matrix = real(ifft2(full)); % the option 'symmetric' is slower, on the graphics card about 100 times
matrix = reshape(matrix(p.order, p.order, :), p.ia^2, []);
end


function r = correlation_coefficient(a, b)
% Same as corr2 for every column of a and b
a = a - mean(a, 1);
b = b - mean(b, 1);
r = double(sum(a .* b, 1) ./ sqrt(sum(a .* a, 1) .* sum(b .* b, 1)));
end


%% ------------------------------------------------------------------------------------------------------------------
%% Correlation peaks
%% ------------------------------------------------------------------------------------------------------------------

function [u, v] = find_displacements(total, p)
% Displacement of the highest correlation peak of every window, NaN without a peak
u = NaN(p.ny, p.nx);
v = u;
neighbours = reshape((-1:1)' + (-1:1) * p.ia, [], 1); % 3 x 3 points around the peak
for first = 1:p.batch:p.windows
    nr = first:min(first + p.batch - 1, p.windows);
    if p.repeat
        matrix = total(:,nr);
    else
        matrix = to_matrix(total(:,nr), p);
    end
    if ~isempty(p.weight)
        if p.limited % outside of the search area: mean value of the matrix
            matrix = matrix - mean(matrix, 1);
        end
        matrix = matrix .* p.weight;
    end
    lowest = double(gather(min(matrix, [], 1)));
    [highest, peak] = max(matrix, [], 1);
    highest = double(gather(highest));
    peak = double(gather(peak));
    height = highest - lowest;
    y = mod(peak - 1, p.ia) + 1;
    x = floor((peak - 1) / p.ia) + 1;
    ok = find(height > 0 & x > 1 & x < p.ia & y > 1 & y < p.ia); % the sub-pixel fit needs all neighbours
    if isempty(ok)
        continue
    end
    points = double(gather(matrix(neighbours + peak(ok) + (ok - 1) * p.ia^2)));
    points = log((points - lowest(ok)) ./ height(ok) * 255);
    if p.subpixfinder == 2
        [dx, dy] = fit_2d_gauss(points);
    else
        [dx, dy] = fit_gauss(points);
    end
    u(nr(ok)) = x(ok) + dx - p.centre;
    v(nr(ok)) = y(ok) + dy - p.centre;
end
end


function [dx, dy] = fit_gauss(f)
% Position of the peak from 3 points in every direction. f: logarithm of the 3 x 3 points, one column per window
% copyright (c) 1998, Uri Shavit, Roi Gurka, Alex Liberzon, Technion - Israel Institute of Technology
% http://urapiv.wordpress.com
dy = (f(4,:) - f(6,:)) ./ (2*f(4,:) - 4*f(5,:) + 2*f(6,:));
dx = (f(2,:) - f(8,:)) ./ (2*f(2,:) - 4*f(5,:) + 2*f(8,:));
end


function [dx, dy] = fit_2d_gauss(f)
% Position of the peak from all 3 x 3 points. f: logarithm of the 3 x 3 points, one column per window
% H. Nobach, M. Honkanen (2005): Two-dimensional Gaussian regression for sub-pixel displacement estimation in
% particle image velocimetry or particle position estimation in particle tracking velocimetry.
% Experiments in Fluids 38: 511-515
[i, j] = meshgrid(-1:1, -1:1); % i: x, j: y
i = i(:);
j = j(:);
c10 = sum(i .* f, 1) / 6;
c01 = sum(j .* f, 1) / 6;
c11 = sum(i .* j .* f, 1) / 4;
c20 = sum((3*i.^2 - 2) .* f, 1) / 6;
c02 = sum((3*j.^2 - 2) .* f, 1) / 6;
dx = (c11.*c01 - 2*c10.*c02) ./ (4*c20.*c02 - c11.^2);
dy = (c11.*c10 - 2*c01.*c20) ./ (4*c20.*c02 - c11.^2);
end


%% ------------------------------------------------------------------------------------------------------------------
%% Progress in the PIVlab window or the command window
%% ------------------------------------------------------------------------------------------------------------------

function display = open_display(opts, pairs)
display = struct('on', false, 'verbose', opts.verbose, 'cancel', false, 'pairs', pairs, 'passes', opts.passes, ...
    'done', 0, 'hgui', [], 'handles', [], 'axis', [], 'last_vectors', tic);
if isempty(opts.use_gui) || opts.use_gui
    display.hgui = getappdata(0, 'hgui');
    if ~isempty(display.hgui) && ishandle(display.hgui)
        display.handles = guihandles(display.hgui);
        display.axis = getappdata(display.hgui, 'pivlab_axis'); % may be on the second monitor
        display.on = true;
    end
end
end


function display = show_progress(display, pass_nr, pair)
% Called before every image pair. display.cancel: the user has pressed the cancel button
if display.on
    percent = display.done / (display.pairs * display.passes) * 100;
    set(display.handles.progress, 'string', ['Pass ' int2str(pass_nr) ' progress: ' int2str((pair-1) / display.pairs * 100) '%'])
    set(display.handles.overall, 'string', ['Total progress: ' int2str(percent) '%'])
    if display.done > 0
        left = toc / percent * (100 - percent); % seconds
        set(display.handles.totaltime, 'string', sprintf('Time left: %02dh %02dm %02ds', ...
            floor(left/3600), floor(mod(left, 3600)/60), floor(mod(left, 60))))
    end
    gui.update_progress(percent) % contains drawnow
    display.cancel = isequal(getappdata(display.hgui, 'cancel'), 1);
elseif display.verbose
    fprintf('.')
end
display.done = display.done + 1;
end


function show_vectors(display, x, y, u, v)
% Preview of the vectors on top of the image
if ~display.on
    return
end
delete(findobj(display.axis, 'type', 'quiver'))
delete(findobj(display.axis, 'Tag', 'pivlab_vector')) % magnitude-colored vectors are line objects
scale = str2double(get(display.handles.vectorscale, 'string'));
part = min(1, display.done / (display.pairs * display.passes));
colorbar(display.axis, 'off')
hold(display.axis, 'on')
quiver(display.axis, x, y, u*scale, v*scale, 'Color', [1-part part 0.15], 'autoscale', 'off')
hold(display.axis, 'off')
drawnow
end
