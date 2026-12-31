%% Tests of piv.piv_FFTensemble (ensemble correlation) with synthetic images, no GUI
%
% The synthetic images are written to temporary .png files. Without the PIVlab window the function
% works without calibration.
%
% Run with:
%   runtests('unittests/test_core_piv_ensemble.m')

function tests = test_core_piv_ensemble
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
addpath(helper_root());
% Synthetic 160x160 image pair with a known integer-pixel uniform shift.
rng(42);
N   = 160;
raw = rand(N);
A   = medfilt2(raw, [5 5], 'symmetric');
B   = circshift(A, [3, -7]);   % known shift: v = +3 px, u = -7 px
testCase.TestData.u_true = -7;
testCase.TestData.v_true =  3;
% 6 identical pairs (12 images) as uint8 PNG files in a temporary folder
folder = tempname(tempdir);
mkdir(folder);
A8 = uint8(A * 255);
B8 = uint8(B * 255);
filePaths = cell(12, 1);
for k = 1:6
    p1 = fullfile(folder, sprintf('img_%02d_A.png', k));
    p2 = fullfile(folder, sprintf('img_%02d_B.png', k));
    imwrite(A8, p1);
    imwrite(B8, p2);
    filePaths{2*k-1} = p1;
    filePaths{2*k}   = p2;
end
testCase.TestData.filePaths = filePaths;
testCase.TestData.folder = folder;
end

function teardownOnce(testCase)
try
    rmdir(testCase.TestData.folder, 's');
catch
end
end

% -------------------------------------------------------------------------
% Single-pass and multi-pass ensemble of 6 pairs
% -------------------------------------------------------------------------

function test_single_pass_6pairs(testCase)
[~,~,u,v] = piv.piv_FFTensemble( ...
    filepath=testCase.TestData.filePaths, interrogationarea=32, ...
    clahe=0, passes=1);
testCase.verifyFalse(any(isnan(u(:))), 'u contains NaN (single-pass 6 pairs)');
testCase.verifyFalse(any(isnan(v(:))), 'v contains NaN (single-pass 6 pairs)');
testCase.verifyEqual(double(median(u(:))), testCase.TestData.u_true, 'AbsTol', 1.5, ...
    'Single-pass ensemble: u does not match expected shift');
testCase.verifyEqual(double(median(v(:))), testCase.TestData.v_true, 'AbsTol', 1.5, ...
    'Single-pass ensemble: v does not match expected shift');
end

function test_multi_pass_6pairs(testCase)
[~,~,u,v] = piv.piv_FFTensemble( ...
    filepath=testCase.TestData.filePaths, interrogationarea=64, ...
    clahe=0, step=32, passes=2, int2=32);
testCase.verifyFalse(any(isnan(u(:))), 'u contains NaN (multi-pass 6 pairs)');
testCase.verifyFalse(any(isnan(v(:))), 'v contains NaN (multi-pass 6 pairs)');
testCase.verifyEqual(double(median(u(:))), testCase.TestData.u_true, 'AbsTol', 0.5, ...
    'Multi-pass ensemble: u should converge closer to true shift');
testCase.verifyEqual(double(median(v(:))), testCase.TestData.v_true, 'AbsTol', 0.5, ...
    'Multi-pass ensemble: v should converge closer to true shift');
end

% -------------------------------------------------------------------------
% Fractions of a pixel: splines in the last pass (see test_core_piv_fftmulti)
% -------------------------------------------------------------------------

function test_sub_pixel_displacement(testCase)
[X, Y] = meshgrid(1:4:388, 1:4:388);
displacements = [0.2 0.8];
for k = 1:2
    d = zeros(size(X)) + displacements(k);
    files = cell(12, 1);
    for i = 1:6
        [A, B] = simulate.gui_images(X, Y, d, d, ImageSize=[384 384], Particles=6000, Diameter=3, ...
            DiameterVariation=0.5, Noise=0, Seed=10*k + i);
        files{2*i-1} = fullfile(testCase.TestData.folder, sprintf('sub_%d_%02d_A.tif', k, i));
        files{2*i} = fullfile(testCase.TestData.folder, sprintf('sub_%d_%02d_B.tif', k, i));
        imwrite(A, files{2*i-1});
        imwrite(B, files{2*i});
    end
    [~,~,u,v] = piv.piv_FFTensemble(filepath=files, interrogationarea=64, step=32, passes=3, int2=32, int3=32, ...
        clahe=0, use_gui=false, verbose=false);
    testCase.verifyEqual(mean_inside(u), displacements(k), 'AbsTol', 0.015, 'u');
    testCase.verifyEqual(mean_inside(v), displacements(k), 'AbsTol', 0.015, 'v');
    [~,~,~,v] = piv.piv_FFTensemble(filepath=files, interrogationarea=64, step=32, passes=3, int2=32, int3=32, ...
        clahe=0, use_gui=false, verbose=false, imdeform_last_pass='*linear');
    testCase.verifyGreaterThan(abs(mean_inside(v) - displacements(k)), 0.02, 'linear interpolation in the last pass');
end
end

% -------------------------------------------------------------------------
% Correlation map output (6th return value)
% -------------------------------------------------------------------------

function test_correlation_map_output(testCase)
[~,~,u,~,~,corr_map] = piv.piv_FFTensemble( ...
    filepath=testCase.TestData.filePaths, interrogationarea=32, clahe=0);
testCase.verifyEqual(size(corr_map), size(u), 'Correlation map has another size than the vector field');
testCase.verifyTrue(all(double(corr_map(:)) >= -1 & double(corr_map(:)) <= 1), ...
    'Correlation map values outside valid Pearson range [-1, 1]');
end

% -------------------------------------------------------------------------
% Error handling - missing required arguments
% -------------------------------------------------------------------------

function test_missing_required_args_throws(testCase)
id = helper_error_id('piv.piv_FFTensemble', 'interrogationarea', 32);
testCase.verifyEqual(id, 'piv:piv_FFTensemble:MissingRequiredInputs');
end

% -------------------------------------------------------------------------
% Sparse particles on a static background (intensity limits)
% -------------------------------------------------------------------------

function test_sparse_particles_background_without_autolimit(testCase)
% Few particles on a bright static background, background subtracted: what is left is noise of a
% few counts. With autolimit off the ensemble must find the particle shift; before the fix
% piv_FFTensemble ignored autolimit, stretched the noise to full intensity and found ~0 px.
S = sparse_background_series();
[~,~,u,v] = piv.piv_FFTensemble(filepath=S.filePaths, interrogationarea=64, step=32, ...
    clahe=0, autolimit=0, bg_img_A=S.bgA, bg_img_B=S.bgB, use_gui=false, verbose=false);
rmdir(S.folder, 's');
testCase.verifyEqual(median(u(:),'omitnan'), S.u_true, 'AbsTol', 1, ...
    'Sparse particles, background subtracted, autolimit off: u wrong');
testCase.verifyEqual(median(v(:),'omitnan'), S.v_true, 'AbsTol', 1, ...
    'Sparse particles, background subtracted, autolimit off: v wrong');
end

function test_autolimit_stretches_the_noise(testCase)
% Same images with autolimit on: stretchlim returns the noise range, the noise dominates. The
% result must differ from the run with autolimit off (shows that the setting is used at all).
S = sparse_background_series();
[~,~,u0] = piv.piv_FFTensemble(filepath=S.filePaths, interrogationarea=64, step=32, ...
    clahe=0, autolimit=0, bg_img_A=S.bgA, bg_img_B=S.bgB, use_gui=false, verbose=false);
[~,~,u1] = piv.piv_FFTensemble(filepath=S.filePaths, interrogationarea=64, step=32, ...
    clahe=0, autolimit=1, bg_img_A=S.bgA, bg_img_B=S.bgB, use_gui=false, verbose=false);
rmdir(S.folder, 's');
testCase.verifyGreaterThan(max(abs(u1(:) - u0(:))), 0, 'autolimit has no effect on the ensemble');
end

function test_fixed_intensity_limits_are_used(testCase)
% autolimit off with minintens / maxintens: the limits must reach the pre-processing. A maximum
% below the particle intensity clips the particles but keeps the shift.
S = sparse_background_series();
[~,~,u,v] = piv.piv_FFTensemble(filepath=S.filePaths, interrogationarea=64, step=32, ...
    clahe=0, autolimit=0, minintens=0, maxintens=0.3, bg_img_A=S.bgA, bg_img_B=S.bgB, ...
    use_gui=false, verbose=false);
[~,~,u_full] = piv.piv_FFTensemble(filepath=S.filePaths, interrogationarea=64, step=32, ...
    clahe=0, autolimit=0, bg_img_A=S.bgA, bg_img_B=S.bgB, use_gui=false, verbose=false);
rmdir(S.folder, 's');
testCase.verifyEqual(median(u(:),'omitnan'), S.u_true, 'AbsTol', 1);
testCase.verifyEqual(median(v(:),'omitnan'), S.v_true, 'AbsTol', 1);
testCase.verifyGreaterThan(max(abs(u(:) - u_full(:))), 0, 'minintens / maxintens have no effect');
end

% -------------------------------------------------------------------------
% Number of pairs
% -------------------------------------------------------------------------

function test_identical_pairs_give_the_same_result(testCase)
% For identical image pairs the ensemble average of the correlations is the same correlation, so
% 6 pairs and 2 pairs must give the same displacement.
[~,~,u6] = piv.piv_FFTensemble( ...
    filepath=testCase.TestData.filePaths, interrogationarea=32, clahe=0);
[~,~,u2] = piv.piv_FFTensemble( ...
    filepath=testCase.TestData.filePaths(1:4), interrogationarea=32, clahe=0);
testCase.verifyEqual(double(median(u6(:))), double(median(u2(:))), 'AbsTol', 0.1, ...
    '6-pair and 2-pair ensembles should agree for identical image pairs');
end

% -------------------------------------------------------------------------
% Graphics card, Rust version: same result as the MATLAB version on the processor
% -------------------------------------------------------------------------

function test_graphics_card(testCase)
testCase.assumeTrue(piv.gpu_available, 'no suitable graphics card');
compare_versions(testCase, 0, 1)
end

function test_rust(testCase)
testCase.assumeTrue(piv_rust.available, 'no Rust version for this computer');
compare_versions(testCase, 1, 0)
end

function test_rust_graphics_card(testCase)
testCase.assumeTrue(piv_rust.available && piv_rust.gpu_available, 'no suitable graphics card');
compare_versions(testCase, 1, 1)
end

function test_rust_graphics_card_after_least_squares_matching(testCase)
% both algorithms keep memory on the graphics card. The ensemble must not get a buffer of the matching: before
% 2026-12-31 it then continued on the processor
testCase.assumeTrue(piv_rust.available && piv_rust.gpu_available, 'no suitable graphics card');
large = repmat(imread(testCase.TestData.filePaths{1}), 4, 4);
piv_rust.piv_FFTlsm('image1', large, 'image2', large, 'interrogationarea', 64, 'step', 32, 'passes', 2, 'int2', 32, 'use_gpu', 1);
text = evalc(['piv.piv_FFTensemble(''filepath'', testCase.TestData.filePaths, ''interrogationarea'', 32, ''use_gui'', false, ' ...
    '''verbose'', false, ''use_rust'', 1, ''use_gpu'', 1);']);
testCase.verifyEmpty(strtrim(text), 'the graphics card was not used');
end

function compare_versions(testCase, use_rust, use_gpu)
masked = false(160);
masked(1:60, 1:60) = true;
none = false(160);
o = {'filepath', testCase.TestData.filePaths, 'interrogationarea', 64, 'use_gui', false, 'verbose', false, ...
    'converted_mask', {masked; masked; masked; masked; masked; masked}};
settings = {{'passes', 1}, {'passes', 1, 'mask_auto', 1}, {'passes', 3, 'int3', 32}, ...
    {'passes', 3, 'int3', 32, 'imdeform', '*spline', 'do_pad', 1}, ...
    {'passes', 3, 'int3', 32, 'imdeform', '*spline', 'do_pad', 1, 'repeat', 1}, ...
    {'passes', 2, 'subpixfinder', 2, 'roi_inpt', [11 21 139 130]}, ...
    {'passes', 2, 'int2', 48, 'highp', 1}, ... % image with decimal numbers, other FFT on the graphics card
    {'passes', 2, 'int2', 48, 'do_pad', 1, 'repeat', 1}, ...
    {'passes', 3, 'int2', 40, 'int3', 34}, ... % 34 = 2 * 17: other method for the FFT
    {'passes', 2, 'converted_mask', {none; masked; none; none; none; none}}};
for k = 1:numel(settings)
    [x,y,u,v,t,c] = piv.piv_FFTensemble(o{:}, settings{k}{:});
    text = evalc('[x2,y2,u2,v2,t2,c2] = piv.piv_FFTensemble(o{:}, settings{k}{:}, ''use_rust'', use_rust, ''use_gpu'', use_gpu);');
    name = sprintf('settings %d', k);
    testCase.verifyEmpty(strtrim(text), [name ': error, another version was used']);
    testCase.verifyClass(u2, 'double', name);
    testCase.verifyClass(c2, 'double', name);
    testCase.verifyEqual({x2, y2, t2}, {x, y, t}, name);
    testCase.verifyEqual(u2, u, 'AbsTol', 2e-3, name);
    testCase.verifyEqual(v2, v, 'AbsTol', 2e-3, name);
    testCase.verifyEqual(c2, c, 'AbsTol', 1e-3, name);
end
end

% -------------------------------------------------------------------------
% One image pair: same result as the regular multipass
% -------------------------------------------------------------------------

function test_one_pair_equals_multipass(testCase)
[X, Y] = meshgrid(1:4:388, 1:4:388);
[A, B] = simulate.gui_images(X, Y, 3 + 2*sin(Y/60), 1.5*cos(X/50), ImageSize=[384 384], Particles=6000, Diameter=2.5, Noise=0.001, Seed=1);
files = {fullfile(testCase.TestData.folder, 'one_A.tif'); fullfile(testCase.TestData.folder, 'one_B.tif')};
imwrite(A, files{1});
imwrite(B, files{2});
o = {'interrogationarea', 64, 'step', 32, 'passes', 3};
settings = {{}, {'mask_auto', 1}, {'imdeform', '*spline', 'do_pad', 1}};
for k = 1:numel(settings)
    s = settings{k};
    s(strcmp(s, 'do_pad')) = {'do_linear_correlation'};
    [~,~,u,v] = piv.piv_FFTmulti('image1', A, 'image2', B, o{:}, s{:}, 'show_warnings', 0);
    for use_rust = 0:double(piv_rust.available)
        [~,~,u2,v2] = piv.piv_FFTensemble('filepath', files, 'clahe', 0, 'use_gui', false, 'verbose', false, ...
            o{:}, settings{k}{:}, 'use_rust', use_rust);
        difference = hypot(double(u) - u2, double(v) - v2);
        name = sprintf('settings %d, Rust %d', k, use_rust);
        testCase.verifyEqual(isnan(u2), isnan(u), name);
        testCase.verifyLessThan(median(difference(:), 'omitnan'), 1e-4, name);
        testCase.verifyLessThan(mean(difference(:) > 0.05), 0.002, name);
    end
end
end

% -------------------------------------------------------------------------
% Errors of the version before 2026-12-30
% -------------------------------------------------------------------------

function test_mask_in_one_pair_only(testCase)
% a mask in one pair removes only this pair from the average; masked in all pairs: typevector 0
none = false(160);
masked = none;
masked(50:110, 50:110) = true;
for pair = [1 6]
    masks = {none; none; none; none; none; none};
    masks{pair} = masked;
    [~,~,u,~,t] = piv.piv_FFTensemble(filepath=testCase.TestData.filePaths, interrogationarea=32, ...
        clahe=0, converted_mask=masks, use_gui=false, verbose=false);
    testCase.verifyFalse(any(isnan(u(:))), sprintf('vectors are missing, mask in pair %d', pair));
    testCase.verifyTrue(all(t(:) == 1));
end
masks = {masked; masked; masked; masked; masked; masked};
[x,y,~,~,t,c] = piv.piv_FFTensemble(filepath=testCase.TestData.filePaths, interrogationarea=32, ...
    clahe=0, converted_mask=masks, use_gui=false, verbose=false);
inside = x >= 50 & x <= 110 & y >= 50 & y <= 110;
testCase.verifyEqual(t == 0, inside);
testCase.verifyTrue(all(c(inside) == 0));
end

function test_black_area_in_one_pair(testCase)
files = testCase.TestData.filePaths;
A = imread(files{3});
A(1:80, 1:80) = 0;
files{3} = fullfile(testCase.TestData.folder, 'black.png');
imwrite(A, files{3});
[~,~,u,~,~,c] = piv.piv_FFTensemble(filepath=files, interrogationarea=32, clahe=0, use_gui=false, verbose=false);
testCase.verifyFalse(any(isnan(u(:))));
testCase.verifyFalse(any(isnan(c(:))), 'NaN in the correlation map');
end

function test_odd_number_of_images(testCase)
% the single image at the end is not used
o = {'interrogationarea', 32, 'clahe', 0, 'use_gui', false, 'verbose', false};
[~,~,u5] = piv.piv_FFTensemble('filepath', testCase.TestData.filePaths(1:5), o{:});
[~,~,u4] = piv.piv_FFTensemble('filepath', testCase.TestData.filePaths(1:4), o{:});
testCase.verifyEqual(u5, u4);
end

function test_different_image_sizes(testCase)
files = testCase.TestData.filePaths;
A = imread(files{5});
files{5} = fullfile(testCase.TestData.folder, 'small.png');
imwrite(A(1:150,:), files{5});
id = helper_error_id('piv.piv_FFTensemble', 'filepath', files, 'interrogationarea', 32, 'clahe', 0, 'use_gui', false, 'verbose', false);
testCase.verifyEqual(id, 'PIVlab:imageSize');
end

function test_images_do_not_fit_into_memory(testCase)
% images that are not kept in the memory are prepared again in every pass: exactly the same result
o = {'filepath', testCase.TestData.filePaths, 'interrogationarea', 64, 'passes', 3, 'use_gui', false, 'verbose', false};
[~,~,u,v,~,c] = piv.piv_FFTensemble(o{:});
for bytes = [0, 5*160*160] % nothing / 2 of 6 pairs in the memory
    [~,~,u2,v2,~,c2] = piv.piv_FFTensemble(o{:}, 'image_memory', bytes);
    testCase.verifyEqual(u2, u);
    testCase.verifyEqual(v2, v);
    testCase.verifyEqual(c2, c);
end
end

function test_progress_and_cancel(testCase)
% invisible window with the elements that are used during the analysis
if ~isempty(getappdata(0, 'hgui'))
    testCase.assumeFail('PIVlab is open');
end
window = figure('Visible', 'off');
names = {'progress', 'overall', 'totaltime', 'vectorscale'};
for k = 1:4
    uicontrol(window, 'Style', 'text', 'Tag', names{k}, 'String', '1');
end
setappdata(window, 'pivlab_axis', axes(window));
setappdata(window, 'handle_toolprogress_bg', uicontrol(window, 'Style', 'text'));
setappdata(window, 'handle_toolprogress_fg', uicontrol(window, 'Style', 'text'));
setappdata(window, 'cancel', 0);
setappdata(0, 'hgui', window);
o = {'filepath', testCase.TestData.filePaths, 'interrogationarea', 64, 'passes', 3, 'clahe', 0, 'cam', import.cam_settings()};
problem = '';
try
    [~,~,u] = piv.piv_FFTensemble(o{:});
    text = get(findobj(window, 'Tag', 'progress'), 'String');
    arrows = numel(findobj(window, 'Type', 'quiver'));
    setappdata(window, 'cancel', 1);
    [x2,~,u2,~,~,c2] = piv.piv_FFTensemble(o{:});
catch e
    problem = e.message;
end
rmappdata(0, 'hgui');
close(window)
testCase.assertEmpty(problem);
testCase.verifyNotEmpty(u);
testCase.verifySubstring(text, 'Pass 3');
testCase.verifyEqual(arrows, 1);
testCase.verifyTrue(isempty(x2) && isempty(u2) && isempty(c2), 'cancel: no result');
end

% -------------------------------------------------------------------------
% Helper
% -------------------------------------------------------------------------

function S = sparse_background_series()
% 40 pairs of 256x256 uint8 images: a static background (gradient + fixed pattern, the same in A
% and B), a few counts of noise per frame and only 6 particles per image, shifted by u = 6,
% v = -5 px. Returns the file list and the minimum intensity background of A and B.
rng(7);
N = 256;
n_pairs = 40;
n_particles = 6;
S.u_true = 6;
S.v_true = -5;
[X, Y] = meshgrid(1:N, 1:N);
background = 10 + 30 * X / N + 5 * rand(N);
S.folder = tempname(tempdir);
mkdir(S.folder);
S.filePaths = cell(2 * n_pairs, 1);
S.bgA = [];
S.bgB = [];
for k = 1:n_pairs
    px = 20 + (N - 40) * rand(n_particles, 1);
    py = 20 + (N - 40) * rand(n_particles, 1);
    brightness = 120 + 80 * rand(n_particles, 1);
    A = background + 3 * rand(N);
    B = background + 3 * rand(N);
    for p = 1:n_particles
        A = A + brightness(p) * exp(-((X - px(p)).^2 + (Y - py(p)).^2) / 2);
        B = B + brightness(p) * exp(-((X - px(p) - S.u_true).^2 + (Y - py(p) - S.v_true).^2) / 2);
    end
    A = uint8(A);
    B = uint8(B);
    S.filePaths{2*k-1} = fullfile(S.folder, sprintf('img_%02d_A.tif', k));
    S.filePaths{2*k} = fullfile(S.folder, sprintf('img_%02d_B.tif', k));
    imwrite(A, S.filePaths{2*k-1});
    imwrite(B, S.filePaths{2*k});
    if isempty(S.bgA)
        S.bgA = A;
        S.bgB = B;
    else
        S.bgA = min(S.bgA, A);
        S.bgB = min(S.bgB, B);
    end
end
end

function m = mean_inside(map)
% mean without the two outer rows and columns
m = mean(double(map(3:end-2, 3:end-2)), 'all', 'omitnan');
end
