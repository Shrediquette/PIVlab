function disparity = measure_disparity(imgs, calib, opts, verbose, backgrounds, progress_target)
%MEASURE_DISPARITY Misalignment between the rectified views of both cameras (disparity correction).
%   Self-calibration after Wieneke, B. (2005), "Stereo-PIV using self-calibration on particle
%   images", Experiments in Fluids 39, 267-280, doi:10.1007/s00348-005-0962-z.
%   disparity = stereo.measure_disparity(imgs, calib, opts)
%   imgs   1x2 cell, pivlab image sets of camera 1 and 2 (pivlab.readImages; pivlab.preprocess sets
%          the image pre-processing, which is used here too). The region of interest of camera 1
%          (imgs{1}.preprocess.Roi, rectified coordinates) is used for both cameras: image data outside it
%          is not used. The masks of both cameras (imgs{k}.mask) are combined for each image pair.
%   calib  stereo.calibrate
%   opts   stereo.defaults() (groups disparity, Parallel, Rust, GPU)
%
% The A image of camera 1 is correlated with the A image of camera 2 (both rectified onto the common
% grid, minimum-intensity background removed, pre-processed), for opts.disparity.Pairs image pairs
% spread over the series (0 = automatic: batches of five pairs until the estimated error of the map,
% stereo.disparity_uncertainty, is below opts.disparity.AutoAccuracy [px rms], or all pairs are used).
% The validated maps are smoothed and averaged, then a smooth model is fitted
% (opts.disparity.Model, stereo.fit_disparity). With opts.disparity.Passes > 1 the disparity is
% measured again on the corrected images and the residual is added, until it is below
% opts.disparity.StopThreshold [px].
%   disparity.u_full, v_full     disparity of every output pixel [px] (camera 1 -> camera 2)
%   disparity.x, y, u_mean_smooth, v_mean_smooth   the map on the PIV grid
%   disparity.raw                first measurement (mean, scatter, number of valid pairs)
%   disparity.fit                model fit of the first measurement
%   disparity.residual_history   [max rms] of each residual measurement inside the overlap
%   disparity.background         minimum-intensity backgrounds used (per camera, [] = none)
% backgrounds (optional): {background of camera 1, of camera 2} (raw camera images, struct with A and B)
%   to use instead of computing them (e.g. disparity.background of an earlier measurement)
% progress_target (optional): text control of the GUI for the progress and the remaining time (gui.pivprogress,
%   as in the PIV analysis; also the progress bar of the GUI)
if nargin < 4
    verbose = true;
end
if nargin < 5
    backgrounds = {};
end
if nargin < 6
    progress_target = [];
end
% progress: one disparity pair takes about as long as reading 50 images for the minimum background (30 with
% parallel processing; measured on 6243 x 4635 px images, the ratio hardly depends on the image size)
pair_units = 50;
if opts.Parallel
    pair_units = 30;
end
d = opts.disparity;
n_all = imgs{1}.pairs;
if imgs{2}.pairs ~= n_all
    error('stereo:measure_disparity', 'Both cameras must have the same number of image pairs (%d and %d).', n_all, imgs{2}.pairs);
end
pairs = 1:n_all;
auto = isequal(d.Pairs, 0);
if auto % automatic number of pairs: all pairs in a spread order, measured in batches until the map is accurate
    pairs = stereo.disparity_pair_order(n_all);
elseif ~isempty(d.Pairs) && d.Pairs < n_all
    pairs = unique(round(linspace(1, n_all, d.Pairs)));
end
hbar = [];
if ~isempty(progress_target)
    expected_pairs = numel(pairs);
    if auto
        expected_pairs = min(20, n_all); % first estimate, grows when more pairs are needed
    end
    units = pair_units * expected_pairs * max(d.Passes, 1);
    if numel(backgrounds) ~= 2
        units = units + background_units(imgs{1}, d) + background_units(imgs{2}, d);
    end
    hbar = gui.pivprogress(units, progress_target);
end
try
    disparity = measure(imgs, calib, opts, verbose, backgrounds, pairs, auto, hbar, pair_units);
catch err
    close_progress(hbar)
    rethrow(err)
end
close_progress(hbar)
end

function disparity = measure(imgs, calib, opts, verbose, backgrounds, pairs, auto, hbar, pair_units)
d = opts.disparity;
% area of the measurement: inside the overlap of both views and inside the region of interest (the same for
% both cameras); the masks of the cameras are added for each image pair in disparity_pair
roi = [];
if ~isempty(imgs{1}.preprocess) && isfield(imgs{1}.preprocess, 'Roi')
    roi = imgs{1}.preprocess.Roi;
end
area = measurement_area(calib, roi);
% image sets that read the A images for the disparity: minimum background, region of interest of camera 1
for k = 1:2
    if numel(backgrounds) == 2
        bg = backgrounds{k};
    else
        bg = stereo.min_background(imgs{k}, d, verbose);
        if ~isempty(hbar)
            hbar.iterate(background_units(imgs{k}, d));
            drawnow
        end
    end
    imgs{k}.background = bg;
    if ~isempty(imgs{k}.preprocess)
        imgs{k}.preprocess.Roi = roi;
    end
end
disparity_background = {imgs{1}.background, imgs{2}.background};

[s, d, workers] = pair_settings(area, opts);
if s.use_gpu == 1
    give_back = onCleanup(@() release_cards(opts.Parallel)); % the PIV analysis needs the memory, too
end
imgs = stereo.rectified_images(imgs, calib, []);
common = constant_inputs(imgs, area, s, d, opts.Parallel);
if auto
    [raw, pairs, accuracy] = measure_auto(common, d, workers, area.calib, pairs, verbose, hbar, pair_units);
else
    raw = measure_once(common, d, workers, pairs, verbose, hbar, pair_units);
    accuracy = stereo.disparity_uncertainty(area.calib, raw, d.Model);
end
[u_grid, v_grid, fit] = model_grid(area.calib, raw, d.Model);
disparity = stereo.disparity_field(calib, raw.x, raw.y, u_grid, v_grid);
disparity.u_mean = raw.u_mean;
disparity.v_mean = raw.v_mean;
disparity.valid_fraction = raw.valid_fraction;
disparity.raw = raw;
disparity.fit = fit;
disparity.model = char(d.Model);
disparity.pairs = pairs;
disparity.auto = auto;
disparity.accuracy_estimate = accuracy;
disparity.roi = roi;

inside = ~area.mask(sub2ind(size(area.mask), min(max(round(double(raw.y)), 1), size(area.mask, 1)), ...
    min(max(round(double(raw.x)), 1), size(area.mask, 2))));
disparity.residual_history = zeros(0, 2);
for it = 2:d.Passes
    imgs = stereo.rectified_images(imgs, calib, disparity);
    common = constant_inputs(imgs, area, s, d, opts.Parallel);
    raw_r = measure_once(common, d, workers, pairs, verbose, hbar, pair_units);
    [ru, rv] = model_grid(area.calib, raw_r, d.Model);
    r = sqrt(ru(inside) .^ 2 + rv(inside) .^ 2);
    disparity.residual_history(end + 1, :) = [max(r), sqrt(mean(r .^ 2))];
    if verbose
        fprintf('Disparity pass %d: residual max %.3g px, rms %.3g px\n', it, max(r), sqrt(mean(r .^ 2)));
    end
    total_u = disparity.u_mean_smooth + ru;
    total_v = disparity.v_mean_smooth + rv;
    keep = rmfield(disparity, {'u_full', 'v_full', 'xq', 'yq', 'x', 'y', 'u_mean_smooth', 'v_mean_smooth'});
    disparity = stereo.disparity_field(calib, raw.x, raw.y, total_u, total_v);
    names = fieldnames(keep);
    for f = 1:numel(names)
        disparity.(names{f}) = keep.(names{f});
    end
    disparity.residual_u = ru;
    disparity.residual_v = rv;
    disparity.raw_residual = raw_r;
    if max(r) < d.StopThreshold
        break
    end
end
% what the correction leaves: the last measurement minus the model fitted to it (for the report and the display)
if isfield(disparity, 'raw_residual')
    disparity.remaining = stereo.disparity_remaining(disparity.raw_residual, disparity.residual_u, disparity.residual_v, fit.used);
else
    disparity.remaining = stereo.disparity_remaining(raw, u_grid, v_grid, fit.used);
end
disparity.background = disparity_background;
end

function n = background_units(img_set, d)
% progress units of the minimum background of one camera: its A images (at most d.MinBackgroundMaxFrames)
n = max(1, min(floor(numel(img_set.filepath) / 2), d.MinBackgroundMaxFrames));
end

function close_progress(hbar)
if ~isempty(hbar)
    close(hbar);
    gui.update_progress(0)
end
end

function area = measurement_area(calib, roi)
% area.mask: true outside the overlap of both views or outside the region of interest (PIVlab mask convention)
% area.outside_roi: true outside the region of interest (these pixels are set to 0 in the images)
% area.rows, area.cols: rows and columns of the region of interest
% area.size: size of the area [height width] (for the automatic window size)
% area.calib: calib with area.mask as mask (for the model fit)
area.mask = calib.mask;
area.outside_roi = [];
area.rows = 1:size(calib.mask, 1);
area.cols = 1:size(calib.mask, 2);
if ~isempty(roi)
    % rows and columns of the region of interest as in preproc.PIVlab_preproc
    area.rows = max(roi(2), 1):min(roi(2) + roi(4), size(calib.mask, 1));
    area.cols = max(roi(1), 1):min(roi(1) + roi(3), size(calib.mask, 2));
    area.outside_roi = true(size(calib.mask));
    area.outside_roi(area.rows, area.cols) = false;
    area.mask = area.mask | area.outside_roi;
end
area.size = [numel(area.rows) numel(area.cols)];
area.calib = calib;
area.calib.mask = area.mask;
end

function [s, d, workers] = pair_settings(area, opts)
% s: settings of the PIV analysis, d: opts.disparity with the used window size
% workers: number of parallel workers, 0 = no parallel processing. The same for all batches of image pairs
d = opts.disparity;
interrogationarea = d.InterrogationArea;
if isempty(interrogationarea)
    interrogationarea = floor(min(area.size) / 10) * 2;
end
d.PassSize2 = min(d.PassSize2, round(interrogationarea / 4) * 2); % second pass at most half the first
% multipass FFT analysis as everywhere in PIVlab (see piv.analyze_pair), only with its own window sizes
s = struct('algorithm', 'fft', 'interrogationarea', interrogationarea, 'step', interrogationarea / 2, 'passes', 2, ...
    'int2', d.PassSize2, 'int3', d.PassSize2, 'int4', d.PassSize2, 'subpixfinder', 1, 'imdeform', '*linear', 'roirect', [], ...
    'mask_auto', 0, 'do_pad', 0, 'repeat', 0, 'repeat_last_pass', 0, 'delta_diff_min', 0, 'compute_uncertainty', 0, ...
    'do_correlation_matrices', 0, 'use_rust', double(opts.Rust), 'use_gpu', double(opts.GPU));
s.use_gpu = double(piv.runs_on_gpu(s));
workers = 0;
if opts.Parallel
    if misc.pivparpool('size') == 0
        misc.pivparpool('open')
    end
    workers = Inf;
    if s.use_gpu == 1 % several workers share the memory of the graphics card
        workers = 0;
        if piv.uses_rust(s)
            workers = piv_rust.gpu_workers(s, size(area.mask));
        end
        if workers == 0 % too little memory: all workers, on the processor
            s.use_gpu = 0;
            workers = Inf;
        end
    end
end
end

function common = constant_inputs(imgs, area, s, d, parallel_processing)
% everything that is the same for all image pairs (common.Value). The workers get it only once: the maps for the
% rectification are large
common.Value = struct('imgs', {imgs}, 'area', rmfield(area, 'calib'), 's', s, 'd', d);
if parallel_processing
    common = parallel.pool.Constant(common.Value);
end
end

function release_cards(parallel_processing)
if parallel_processing
    wait(parfevalOnAll(@piv_rust.release_gpu, 0))
else
    piv_rust.release_gpu
end
end

function raw = measure_once(common, d, workers, pairs, verbose, hbar, pair_units)
% one disparity measurement over the selected image pairs
n = numel(pairs);
out = cell(n, 1);
if workers > 0
    parfor (i = 1:n, workers)
        out{i} = disparity_pair(common.Value, pairs(i)); %#ok<PFBNS>
        if ~isempty(hbar)
            hbar.iterate(pair_units);
        end
    end
else
    for i = 1:n
        out{i} = disparity_pair(common.Value, pairs(i));
        if ~isempty(hbar)
            hbar.iterate(pair_units);
            drawnow % the progress timer updates the GUI
        end
        if verbose
            fprintf('  disparity: image pair %d of %d\n', i, n);
        end
    end
end
sz = size(out{1}.x);
u_filt = zeros([sz n]); v_filt = u_filt; u_smooth = u_filt; v_smooth = u_filt;
for i = 1:n
    u_filt(:,:,i) = out{i}.u_filt;
    v_filt(:,:,i) = out{i}.v_filt;
    u_smooth(:,:,i) = out{i}.u_filt_smooth;
    v_smooth(:,:,i) = out{i}.v_filt_smooth;
end
raw = raw_from_frames(out{1}.x, out{1}.y, u_filt, v_filt, u_smooth, v_smooth, d);
end

function [raw, measured, accuracy] = measure_auto(common, d, workers, calib, order, verbose, hbar, pair_units)
% first disparity measurement with an automatic number of image pairs: batches of five pairs in the spread
% order (stereo.disparity_pair_order) until the estimated error of the map (stereo.disparity_uncertainty) is
% below d.AutoAccuracy or all pairs are used. At least ten pairs (five per half of the estimate).
% common, d, workers: see constant_inputs, pair_settings
batch_size = 5;
n_all = numel(order);
allotted = min(20, n_all); % pairs counted in the progress total (stereo.measure_disparity)
measured = [];
accuracy = NaN;
raw = [];
for first = 1:batch_size:n_all
    batch = order(first:min(first + batch_size - 1, n_all));
    if ~isempty(hbar) && numel(measured) + numel(batch) > allotted % more pairs than the progress expected
        hbar.set_total(hbar.N + pair_units * numel(batch) * max(d.Passes, 1));
        allotted = allotted + numel(batch);
    end
    part = measure_once(common, d, workers, batch, verbose, hbar, pair_units);
    if isempty(raw)
        raw = part;
    else
        raw = raw_from_frames(raw.x, raw.y, cat(3, raw.u_frames, part.u_frames), cat(3, raw.v_frames, part.v_frames), ...
            cat(3, raw.u_smooth_frames, part.u_smooth_frames), cat(3, raw.v_smooth_frames, part.v_smooth_frames), d);
    end
    measured = [measured batch]; %#ok<AGROW>
    if numel(measured) >= 2 * batch_size
        accuracy = stereo.disparity_uncertainty(calib, raw, d.Model);
        if verbose
            fprintf('Disparity: %d image pairs, estimated accuracy %.2f px rms\n', numel(measured), accuracy);
        end
        if accuracy < d.AutoAccuracy
            break
        end
    end
end
if isnan(accuracy)
    accuracy = stereo.disparity_uncertainty(calib, raw, d.Model);
end
% the result in the order of the pair numbers (as a measurement of fixed pairs)
[measured, k] = sort(measured);
raw = raw_from_frames(raw.x, raw.y, raw.u_frames(:, :, k), raw.v_frames(:, :, k), ...
    raw.u_smooth_frames(:, :, k), raw.v_smooth_frames(:, :, k), d);
end

function raw = raw_from_frames(x, y, u_filt, v_filt, u_smooth, v_smooth, d)
% statistics of one disparity measurement from the validated (and smoothed) maps of its image pairs
raw.x = x;
raw.y = y;
raw.u_mean = mean(u_smooth, 3, 'omitnan');
raw.v_mean = mean(v_smooth, 3, 'omitnan');
raw.u_mean_smooth = misc.smoothn(raw.u_mean, d.SmoothMean);
raw.v_mean_smooth = misc.smoothn(raw.v_mean, d.SmoothMean);
raw.valid_fraction = squeeze(mean(~isnan(u_filt), [1 2])); % per image pair
% statistics of the validated vectors (for the model fits and diagnostics)
raw.u = mean(u_filt, 3, 'omitnan');
raw.v = mean(v_filt, 3, 'omitnan');
raw.u_std = std(u_filt, 0, 3, 'omitnan');
raw.v_std = std(v_filt, 0, 3, 'omitnan');
raw.n_valid = sum(~isnan(u_filt) & ~isnan(v_filt), 3);
raw.u_frames = u_filt;
raw.v_frames = v_filt;
raw.u_smooth_frames = u_smooth; % to add more image pairs later (automatic number of pairs)
raw.v_smooth_frames = v_smooth;
end

function r = disparity_pair(common, pair)
% camera 1 A image against camera 2 A image (rectified, background removed, pre-processed), only inside the
% measurement area and outside the masks of both cameras. common: see constant_inputs
[imgs, area, d] = deal(common.imgs, common.area, common.d);
image1 = area_image(imgs{1}, pair, area);
image2 = area_image(imgs{2}, pair, area);
mask = area.mask | camera_mask(imgs{1}, pair) | camera_mask(imgs{2}, pair);
p = piv.analyze_prepared_pair(image1, image2, mask, common.s);
[u_filt, v_filt] = postproc.PIVlab_postproc(u=p.u, v=p.v, calu=1, calv=1, valid_vel=[], do_stdev_check=1, ...
    stdthresh=d.StdevThreshold, do_local_median=1, neigh_thresh=d.LocalMedianThreshold);
r.x = p.x;
r.y = p.y;
r.u_filt = double(u_filt);
r.v_filt = double(v_filt);
r.u_filt_smooth = double(misc.smoothn(u_filt, d.SmoothFrame));
r.v_filt_smooth = double(misc.smoothn(v_filt, d.SmoothFrame));
end

function img = area_image(imgs, pair, area)
% A image of an image pair (rectified, background removed, pre-processed). With a region of interest, no image
% data from outside it is used: the automatic intensity limits are taken inside the region of interest, and
% the pixels outside it are set to 0.
if isempty(area.outside_roi)
    img = pivlab.getImage(imgs, pair);
    return
end
pre = imgs.preprocess;
plain = imgs;
plain.preprocess = [];
img = pivlab.getImage(plain, pair); % background removed, not pre-processed
if ~isempty(pre)
    if pre.AutoLimit
        part = img(area.rows, area.cols);
        lim = piv_rust.image_step('limits', part);
        if isempty(lim)
            lim = stretchlim(part);
        end
        pre.AutoLimit = false;
        pre.MinIntensity = lim(1);
        pre.MaxIntensity = lim(2);
    end
    img = piv.prepare_image(img, preprocess_settings(pre));
end
img(area.outside_roi) = 0;
end

function s = preprocess_settings(pre)
% imgs.preprocess (names of pivlab.preprocess) -> settings of piv.prepare_image
s.clahe = double(pre.CLAHE);
s.clahesize = pre.CLAHESize;
s.highp = double(pre.Highpass);
s.highpsize = pre.HighpassSize;
s.intenscap = double(pre.IntensityCapping);
s.wienerwurst = double(pre.Wiener);
s.wienerwurstsize = pre.WienerSize;
s.autolimit = double(pre.AutoLimit);
s.minintens = pre.MinIntensity;
s.maxintens = pre.MaxIntensity;
s.roirect = pre.Roi;
end

function m = camera_mask(imgs, pair)
% mask of one camera for an image pair (logical image, false = no mask), as in pivlab.analyze
m = false(imgs.imageSize);
if ~isfield(imgs, 'mask') || isempty(imgs.mask)
    return
end
if islogical(imgs.mask) || isnumeric(imgs.mask)
    m = logical(imgs.mask);
elseif iscell(imgs.mask) && numel(imgs.mask) >= pair && ~isempty(imgs.mask{pair})
    entry = imgs.mask{pair};
    if islogical(entry) || isnumeric(entry)
        m = logical(entry);
    else % PIVlab mask objects (masks_in_frame)
        m = mask.convert_masks_to_binary(imgs.imageSize, entry);
    end
end
end

function [u_grid, v_grid, fit] = model_grid(calib, raw, model)
% disparity map on the PIV grid from one measurement
fit = stereo.fit_disparity(calib, raw, model);
u_grid = fit.u;
v_grid = fit.v;
end
