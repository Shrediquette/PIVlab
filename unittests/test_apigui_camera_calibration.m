function tests = test_apigui_camera_calibration
%TEST_APIGUI_CAMERA_CALIBRATION A camera calibration made in the PIVlab GUI (ChArUco board images,
%standard and tilted camera model, rectification) and used by the command-line API.
%   The board images are made with simulate.charuco_image (pinhole camera with lens distortion).
%   (The tilted model in parallel analyses and the ensemble: test_apigui_results.)
%   Run with: results = runtests('unittests/test_apigui_camera_calibration.m')
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
helper_setup_once(testCase);
addpath(fullfile(testCase.TestData.Root, 'unittests', 'parity', 'mocks'), '-begin');   % uigetfile / uiputfile
% PIV images (fisheye example) and board images of the same size
files = helper_files('distortion', 3);
testCase.TestData.Files = files;
sz = size(imread(files{1}), [1 2]);
[testCase.TestData.Boards, testCase.TestData.RectBoard, testCase.TestData.TrueK] = board_images(testCase.TestData.Dir, sz);
end

function teardownOnce(testCase)
rmpath(fullfile(testCase.TestData.Root, 'unittests', 'parity', 'mocks'));
helper_teardown_once(testCase);
end

%% ------------------------------------------------------------------ standard and tilted camera model

function test_standard_model_gui_to_api(testCase)
calibration_gui_to_api(testCase, false);
end

function test_tilted_model_gui_to_api(testCase)
calibration_gui_to_api(testCase, true);
end

function calibration_gui_to_api(testCase, tilted)
D = testCase.TestData.Dir;
name = 'standard';
if tilted, name = 'tilted'; end
helper_start_pivlab(1);
helper_gui_load_images(testCase.TestData.Files);
calibrate_in_gui(testCase.TestData.Boards, tilted);
cp = gui.retr('cameraParams');
testCase.assertNotEmpty(cp, 'no camera parameters estimated');
testCase.verifyEqual(logical(gui.retr('cam_use_tilted_model')), tilted);
% the estimated focal length is close to the true one (synthetic camera)
testCase.verifyEqual(cp.Intrinsics.FocalLength, testCase.TestData.TrueK, 'RelTol', 0.02);
% "Save camera parameters"
setappdata(0,'parity_mock_file',{D, ['camera_' name '.mat']});
preproc.cam_saveparams_Callback([],[],[]);
testCase.verifyTrue(isfile(fullfile(D, ['camera_' name '.mat'])));
% undistortion on, view "same size as input", rectification with the oblique board image
enable_undistortion(2);
enable_rectification(testCase.TestData.RectBoard);
testCase.verifyEqual(gui.retr('cam_use_rectification'), 1);
% the rectified board is a regular grid (rectification computed from this camera model)
[rms_px, scale_ratio, checker_px, rms_ref] = rectified_grid_quality(testCase.TestData.RectBoard, testCase.TestData.Boards{1});
fprintf(['%s model: rectified board: residual of a similarity fit %.2f px = %.3f checkers (checker %.1f px), ' ...
    'x/y scale ratio %.4f; front view, undistorted only: %.3f checkers\n'], name, rms_px, rms_px/checker_px, checker_px, scale_ratio, rms_ref);
% (the synthetic board images limit the accuracy: the front view, only undistorted, is the reference)
testCase.verifyLessThan(rms_px/checker_px, 2*rms_ref, 'rectified board is not a regular grid');
testCase.verifyEqual(scale_ratio, 1, 'AbsTol', 0.01);
% ROI and mask, analysis
sz = gui.retr('expected_image_size');
roi = [round(sz(2)*0.2) round(sz(1)*0.2) round(sz(2)*0.6) round(sz(1)*0.6)];
gui.put('roirect', roi);
gui.put('masks_in_frame', {{'ROI_object_rectangle',[roi(1)+50 roi(2)+50 100 80]}, {}, {}});
helper_gui_analyze();
rl = gui.retr('resultslist');
gui_img = import.get_img(1);
export.save_session_function(D, ['session_' name '.mat']);
helper_close_pivlab();

% API with the session as camera source: same corrected image, same result
raw = pivlab.readImages(testCase.TestData.Files, "pairwise");
s = pivlab.loadSettings(fullfile(D, ['session_' name '.mat']));
r = pivlab.loadSession(fullfile(D, ['session_' name '.mat']));
imgs = pivlab.preprocess(raw, Camera=fullfile(D, ['session_' name '.mat']), Settings=s, Mask=r.images.mask, Verbose=false);
testCase.verifyEqual(imgs.cam.use_rectification, 1);
testCase.verifyEqual(imgs.imageSize, sz);
api_img = pivlab.getImage(imgs, 1, Preprocessed=false);
testCase.verifyEqual(api_img, gui_img(:,:,1), 'corrected image API vs GUI');
res = pivlab.analyze(imgs, Settings=s, Verbose=false);
for k = 1:3
    testCase.verifyEqual(res.px.u_raw(:,:,k), rl{3,k}, sprintf('%s: raw u pair %d API vs GUI', name, k));
end
testCase.verifyEqual(res.typevector_raw(:,:,1), rl{5,1}, 'mask from the GUI fits');
% API with the "Save camera parameters" file: undistortion without rectification
p = pivlab.preprocess(raw, Camera=fullfile(D, ['camera_' name '.mat']), CameraView="same", Verbose=false);
testCase.verifyEqual(logical(p.cam.use_tilted_model), tilted);
testCase.verifyEqual(p.cam.use_rectification, 0);
q = pivlab.preprocess(raw, Camera=fullfile(D, ['session_' name '.mat']), Rectification=false, Verbose=false);
testCase.verifyEqual(pivlab.getImage(p, 1, Preprocessed=false), pivlab.getImage(q, 1, Preprocessed=false), ...
    'parameter file and session give the same undistortion');
% the API result saved as a session opens in the GUI with undistortion + rectification switched on
pivlab.saveSession(res, fullfile(D, ['api_' name '.mat']), Verbose=false);
helper_start_pivlab(1);
import.load_session_Callback(1, fullfile(D, ['api_' name '.mat'])); drawnow;
h = gui.gethand;
testCase.verifyEqual(gui.retr('cam_use_calibration'), 1);
testCase.verifyEqual(gui.retr('cam_use_rectification'), 1);
testCase.verifyEqual(h.calib_usecalibration.Value, 1);
testCase.verifyEqual(logical(gui.retr('cam_use_tilted_model')), tilted);
img2 = import.get_img(1);
testCase.verifyEqual(img2(:,:,1), gui_img(:,:,1), 'image in the GUI after loading the API session');
helper_close_pivlab();
end

function test_mirrored_rectification_board(testCase)
% board image seen from behind the light sheet (mirrored): the buttons of the "Rectification image
% data" panel and "Enable image rectification" work, the rectified image is not mirrored against the
% camera image (it is the mirror image of the rectified front view)
D = testCase.TestData.Dir;
mirrored_board = fullfile(D, 'board_rectification_mirrored.png');
imwrite(fliplr(imread(testCase.TestData.RectBoard)), mirrored_board);
helper_start_pivlab(1);
helper_gui_load_images(testCase.TestData.Files);
calibrate_in_gui(testCase.TestData.Boards, false);
enable_undistortion(2);
h = gui.gethand;
ax = gui.retr('pivlab_axis');
% detection: same corners as in the front view, mirrored back
dims = [17 22];
[p_front, m_front] = preproc.cam_detect_charuco(imread(testCase.TestData.RectBoard), dims, 'DICT_4X4_1000', 10, 7, 'Black');
[p_back, m_back] = preproc.cam_detect_charuco(imread(mirrored_board), dims, 'DICT_4X4_1000', 10, 7, 'Black');
testCase.verifyFalse(m_front);
testCase.verifyTrue(m_back);
both = all(~isnan(p_front), 2) & all(~isnan(p_back), 2);
testCase.verifyGreaterThan(nnz(both), 0.8*size(p_front, 1), 'mirrored board: corners missing');
w = size(imread(mirrored_board), 2);
testCase.verifyEqual(p_back(both, 1), w + 1 - p_front(both, 1), 'AbsTol', 0.1);
testCase.verifyEqual(p_back(both, 2), p_front(both, 2), 'AbsTol', 0.1);
% the three preview buttons
gui.put('cam_selected_rectification_image', mirrored_board);
preproc.cam_rectification_show_points_Callback([],[],[]); drawnow;
testCase.verifyNotEmpty(findobj(ax, 'Type', 'line'), 'no detected markers shown');
preproc.cam_rectification_show_rectified_Callback([],[],[]); drawnow;
preview_back = getimage(ax);
before = findobj(0, 'Type', 'figure');
preproc.cam_rectification_show_cam_position_Callback([],[],[]); drawnow;
camfig = setdiff(findobj(0, 'Type', 'figure'), before);
testCase.verifyNumElements(camfig, 1, 'no camera position figure');
close(camfig);
gui.put('cam_selected_rectification_image', testCase.TestData.RectBoard);
preproc.cam_rectification_show_rectified_Callback([],[],[]); drawnow;
preview_front = getimage(ax);
% output size can differ by a pixel (rounding of the output extent): compare the common part
testCase.verifyEqual(size(preview_back), size(preview_front), 'AbsTol', 2);
n = min(size(preview_back, [1 2]), size(preview_front, [1 2]));
c = corr2(double(preview_back(1:n(1), 1:n(2))), double(fliplr(preview_front(1:n(1), end-n(2)+1:end))));
fprintf('mirrored board: rectified preview vs mirrored front preview: correlation %.3f\n', c);
testCase.verifyGreaterThan(c, 0.9, 'rectified mirrored board is not the mirror image of the rectified front view');
% rectification with the mirrored board: regular grid (detected in the mirrored rectified image)
enable_rectification(mirrored_board);
testCase.verifyEqual(gui.retr('cam_use_rectification'), 1);
cam = import.cam_settings(FromGUI=true);
[rms_px, scale_ratio, checker_px] = grid_fit(fliplr(preproc.cam_undistort_with(imread(mirrored_board), cam)));
% spatial calibration [mm/px] (the reference corners differ: the board diagonal is the other one)
scale_back = str2double(h.realdist.String) / str2double(h.pixeldist.String);
% reference: the same rectification with the board image as recorded from the front
enable_rectification(testCase.TestData.RectBoard);
cam = import.cam_settings(FromGUI=true);
[rms_ref, ~, checker_ref] = grid_fit(preproc.cam_undistort_with(imread(testCase.TestData.RectBoard), cam));
fprintf('mirrored board: rectified grid residual %.3f checkers (front view: %.3f), x/y scale ratio %.4f\n', ...
    rms_px/checker_px, rms_ref/checker_ref, scale_ratio);
testCase.verifyLessThan(rms_px/checker_px, 1.2*rms_ref/checker_ref + 0.01, 'rectified mirrored board is worse than the front view');
testCase.verifyEqual(scale_ratio, 1, 'AbsTol', 0.01);
scale_front = str2double(h.realdist.String) / str2double(h.pixeldist.String);
fprintf('mirrored board: spatial calibration %.5f mm/px (front view: %.5f)\n', scale_back, scale_front);
testCase.verifyEqual(scale_back, scale_front, 'RelTol', 0.01,'spatial calibration differs from the front view');
helper_close_pivlab();
end

function test_mirrored_lens_calibration_boards(testCase)
% "Estimate cam parameters" with every second board image seen from behind (mirrored): all images are
% used, the focal length is the same as with the front views only
D = testCase.TestData.Dir;
boards = testCase.TestData.Boards;
for k = 2:2:numel(boards)
    boards{k} = fullfile(D, sprintf('board_mirrored_%02d.png', k));
    imwrite(fliplr(imread(testCase.TestData.Boards{k})), boards{k});
end
helper_start_pivlab(1);
helper_gui_load_images(testCase.TestData.Files);
calibrate_in_gui(boards, false);
cp = gui.retr('cameraParams');
testCase.assertNotEmpty(cp, 'no camera parameters estimated with mirrored board images');
fprintf('mirrored lens calibration boards: %d of %d images used, focal length %.1f / %.1f px (true %.1f)\n', ...
    cp.NumPatterns, numel(boards), cp.Intrinsics.FocalLength, testCase.TestData.TrueK(1));
testCase.verifyGreaterThanOrEqual(cp.NumPatterns, numel(boards) - 2, 'mirrored board images not used');
testCase.verifyEqual(cp.Intrinsics.FocalLength, testCase.TestData.TrueK, 'RelTol', 0.02);
helper_close_pivlab();
end

function test_calibration_buttons_in_workflow_order(testCase)
% the buttons of "Camera calibration" and "Image rectification" are enabled only when the data
% they need exists
helper_start_pivlab(1);
helper_gui_load_images(testCase.TestData.Files);
h = gui.gethand;
calib_needs_params = [h.calib_saveparams h.calib_showdistortion h.calib_viewtype h.calib_showcams ...
    h.calib_showreproject h.calib_usecalibration h.rect_load_imgs];
rect_needs_image = [h.rect_show_points h.rect_show_rectified h.rect_show_cam_position h.calib_upscale h.calib_userectification];
preproc.cam_calibration_Callback([],[],[]); drawnow;
verify_enable(testCase, h.calib_load_imgs, 'on', 'start');
verify_enable(testCase, [h.calib_estimateparams h.calib_clearparams calib_needs_params rect_needs_image], 'off', 'start');
% target images selected
gui.put('cam_selected_target_images', testCase.TestData.Boards);
gui.update_calibration_buttons(h);
verify_enable(testCase, [h.calib_estimateparams h.calib_clearparams], 'on', 'target images');
verify_enable(testCase, [calib_needs_params rect_needs_image], 'off', 'target images');
% camera parameters estimated (the buttons are set after gui.toolsavailable(1))
calibrate_in_gui(testCase.TestData.Boards, false);
verify_enable(testCase, calib_needs_params, 'on', 'parameters estimated');
verify_enable(testCase, rect_needs_image, 'off', 'parameters estimated');
% rectification image selected
preproc.cam_rectification_Callback([],[],[]); drawnow;
gui.put('cam_selected_rectification_image', testCase.TestData.RectBoard);
gui.update_calibration_buttons(h);
verify_enable(testCase, rect_needs_image, 'on', 'rectification image');
% "Clear parameters": back to the start
preproc.cam_clearparams_Callback([],[],[]); drawnow;
verify_enable(testCase, [h.calib_estimateparams h.calib_clearparams calib_needs_params rect_needs_image], 'off', 'cleared');
helper_close_pivlab();
end

function verify_enable(testCase, controls, expected, step)
for k = 1:numel(controls)
    testCase.verifyEqual(controls(k).Enable, expected, sprintf('%s: "%s"', step, string(controls(k).String(1))));
end
end

function test_tilted_model_background(testCase)
% tilted model: the mean background is made from the corrected images (not shifted against them),
% GUI = API (parallel analysis with the tilted model: test_apigui_results)
D = testCase.TestData.Dir;
helper_start_pivlab(1);
helper_gui_load_images(testCase.TestData.Files);
calibrate_in_gui(testCase.TestData.Boards, true);
enable_undistortion(2);
h = gui.gethand;
gui.quick3_Callback([],[]);
set(h.bg_subtract,'Value',2); preproc.generate_BG_img(); drawnow;
bgA = gui.retr('bg_img_A');
cam = import.cam_settings(FromGUI=true);
testCase.verifyTrue(logical(cam.use_tilted_model));
% mean of the corrected A images, computed here
acc = zeros(size(bgA));
acc_double = zeros(size(bgA)); % without the rounding / clipping of every corrected image to 8 bit
files = testCase.TestData.Files;
for k = 1:2:numel(files)
    acc = acc + double(preproc.cam_undistort_with(imread(files{k}), cam));
    acc_double = acc_double + preproc.cam_undistort_with(double(imread(files{k})), cam);
end
mean_here = acc / (numel(files)/2);
mean_double = min(max(acc_double / (numel(files)/2), 0), 255); % clipped like the 8 bit background
% The background is the mean of the raw images, undistorted once. The interpolation is linear, so that
% is the mean of the undistorted images computed in double precision (clipped to 0...255 like the 8 bit
% background). The 8 bit undistorted images differ more: each one is clipped where the interpolation
% overshoots, e.g. below 0 next to sharp particles on the black background of the synthetic example.
% Not shifted: the deviation is much smaller than the one of a background shifted by 1 px.
dev = abs(double(bgA) - mean_here);
dev_shifted = abs(double(circshift(bgA, [0 1])) - mean_here);
dev_double = abs(double(bgA) - mean_double);
fprintf(['tilted model: background vs mean of the corrected images: mean deviation %.3f counts ' ...
    '(shifted by 1 px: %.3f); vs mean in double precision: %.2f %% of the pixels > 1 count\n'], mean(dev(:)), ...
    mean(dev_shifted(:)), 100*mean(dev_double(:) > 1));
testCase.verifyLessThan(mean(dev(:)), 0.2*mean(dev_shifted(:)), 'background is shifted against the corrected images');
testCase.verifyLessThan(mean(dev_double(:) > 1), 0.01, 'background is not the mean of the corrected images');
helper_gui_analyze();
rl_serial = gui.retr('resultslist');
export.save_session_function(D, 'tilted_bg.mat');
helper_close_pivlab();
s = pivlab.loadSettings(fullfile(D, 'tilted_bg.mat'));
imgs = pivlab.preprocess(pivlab.readImages(files, "pairwise"), Camera=fullfile(D, 'tilted_bg.mat'), Settings=s, Verbose=false);
testCase.verifyEqual(double(imgs.background.A), double(bgA), 'AbsTol', 1);
res = pivlab.analyze(imgs, Settings=s, Verbose=false);
for k = 1:3
    testCase.verifyEqual(res.px.u_raw(:,:,k), rl_serial{3,k}, sprintf('API vs GUI, pair %d', k));
end
end

%% ------------------------------------------------------------------ helpers

function [boards, rect, K] = board_images(D, sz)
% 12 views of a ChArUco board through a lens with barrel distortion, and one oblique view of the
% board in the measurement plane (for the rectification)
f = 0.8*sz(2);
dims = [17 22]; checker = 10; marker = 7;
board_center = [(dims(2)-2)*checker/2, (dims(1)-2)*checker/2, 0];
cam = simulate.camera(ImageSize=sz, FocalLength=f, RadialDistortion=[-0.12 0.02], ...
    Position=board_center + [0 0 -330], Target=board_center);
K = cam.intrinsics.FocalLength;   % true focal length [fx fy]
poses = [0 0 0; 20 0 0; -20 0 0; 0 20 0; 0 -20 0; 15 15 10; -15 15 -10; 15 -15 20; -15 -15 -20; 25 10 5; -10 25 0; 10 -25 15];
boards = cell(size(poses,1),1);
for k = 1:size(poses,1)
    a = poses(k,:);
    R = rot_z(a(3)) * rot_y(a(2)) * rot_x(a(1));
    t = board_center' - R*board_center' + [0; 0; 40*(mod(k,3)-1)];
    I = simulate.charuco_image(cam, PatternDims=dims, CheckerSize=checker, MarkerSize=marker, ...
        BoardPose=rigidtform3d(R, t'), Blur=0.7, Noise=0.0002);
    boards{k} = fullfile(D, sprintf('board_%02d.png', k));
    imwrite(I, boards{k});
end
R = rot_y(30);
I = simulate.charuco_image(cam, PatternDims=dims, CheckerSize=checker, MarkerSize=marker, ...
    BoardPose=rigidtform3d(R, (board_center' - R*board_center')'), Blur=0.7);
rect = fullfile(D, 'board_rectification.png');
imwrite(I, rect);
end

function R = rot_x(a)
R = [1 0 0; 0 cosd(a) -sind(a); 0 sind(a) cosd(a)];
end

function R = rot_y(a)
R = [cosd(a) 0 sind(a); 0 1 0; -sind(a) 0 cosd(a)];
end

function R = rot_z(a)
R = [cosd(a) -sind(a) 0; sind(a) cosd(a) 0; 0 0 1];
end

function calibrate_in_gui(boards, tilted)
h = gui.gethand;
set(h.calib_rows,'String','17'); set(h.calib_columns,'String','22');
set(h.calib_checkersize,'String','10'); set(h.calib_markersize,'String','7');
set(h.calib_origincolor,'Value',1);
set(h.calib_use_tilted_model,'Value',double(tilted));
gui.put('cam_selected_target_images', boards);
preproc.cam_estimateparams_Callback([],[],[]); drawnow;
end

function enable_undistortion(viewtype)
h = gui.gethand;
h.calib_viewtype.Value = viewtype;
h.calib_usecalibration.Value = 1;
preproc.cam_enable_cam_calib_Callback(h.calib_usecalibration,[],[]); drawnow;
end

function enable_rectification(board)
h = gui.gethand;
gui.put('cam_selected_rectification_image', board);
h.calib_userectification.Value = 1;
preproc.cam_enable_cam_rectification_Callback(h.calib_userectification,[],[]); drawnow;
end

function [rms_px, scale_ratio, checker_px, rms_ref] = rectified_grid_quality(board, front_board)
% detect the board corners in the corrected (undistorted + rectified) board image and fit a
% similarity transform (rotation, one scale, shift) to the board coordinates. Reference: the
% front view of the board, only undistorted (residual in checkers)
cam = import.cam_settings(FromGUI=true);
[rms_px, scale_ratio, checker_px] = grid_fit(preproc.cam_undistort_with(imread(board), cam));
cam.use_rectification = 0;
[r2, ~, c2] = grid_fit(preproc.cam_undistort_with(imread(front_board), cam));
rms_ref = r2/c2;
end

function [rms_px, scale_ratio, checker_px] = grid_fit(I)
h = gui.gethand;
dims = [str2double(h.calib_rows.String) str2double(h.calib_columns.String)];
pts = detectCharucoBoardPoints(I, dims, 'DICT_4X4_1000', 10, 7, 'RefineCorners', true, 'MarkerSizeRange', [0.005 1]);
wp = patternWorldPoints("charuco-board", dims, 10);
ok = all(isfinite(pts), 2);
pts = pts(ok,:); wp = wp(ok,:);
A = fitgeotform2d(wp, pts, 'affine');
M = A.A(1:2,1:2);
sx = norm(M(:,1)); sy = norm(M(:,2));
scale_ratio = sx/sy;
S = fitgeotform2d(wp, pts, 'similarity');
d = transformPointsForward(S, wp) - pts;
rms_px = sqrt(mean(sum(d.^2, 2)));
checker_px = 10 * S.Scale;
end
