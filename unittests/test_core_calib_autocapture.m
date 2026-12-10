%% Tests for the automatic capture of calibration images (PIVlab_capture_charuco_detector)
%
% Sharpness: acquisition.calib_edge_width (blur of the checker edges), acquisition.calib_corner_noise
% (precision of the corners). Novelty: acquisition.calib_view (pose of the board), acquisition.calib_view_set
% (views taken, decision, status). Synthetic boards (simulate.charuco_image) and exact corner lists.
% Background and the simulations behind the limits: dev_notes/charuco_auto_capture.md
%
% Run with:
%   runtests('unittests/test_core_calib_autocapture.m')

function tests = test_core_calib_autocapture
tests = functiontests(localfunctions);
end

function setupOnce(~)
addpath(helper_root());
end

% -------------------------------------------------------------------------
% Sharpness
% -------------------------------------------------------------------------

function test_edge_width_gaussian_blur(testCase)
% the edge width follows a Gaussian blur from 1 to 3 px within 10 % (sharp: below 0.5 px); noise does not matter
[I0, ~, b] = board_image(6, [-25 10]);
for blur = [1 1.5 2 3]
	rng(round(10 * blur));
	I = uint8(imgaussfilt(I0, blur) + 5 * randn(size(I0)));
	pts = detect(I, b);
	ew = acquisition.calib_edge_width(I, pts, b.dims, b.marker / b.checker);
	expected = sqrt(blur^2 + 0.33^2); % with the blur of a sharp edge (pixel size, rendering)
	testCase.verifyEqual(ew.median, expected, 'RelTol', 0.1, sprintf('blur %.1f px', blur));
	testCase.verifyGreaterThan(ew.n, 40);
end
pts = detect(uint8(I0), b);
ew = acquisition.calib_edge_width(uint8(I0), pts, b.dims, b.marker / b.checker);
testCase.verifyLessThan(ew.p80, 0.5, 'sharp board');
end

function test_edge_width_small_checkers(testCase)
% 39 px checkers: the black marker border is close to the edge; blur must still not read too low
[I0, ~, b] = board_image(6, [-25 10], [825 1100]);
rng(1);
I = uint8(imgaussfilt(I0, 1.5) + 3 * randn(size(I0)));
pts = detect(I, b);
ew = acquisition.calib_edge_width(I, pts, b.dims, b.marker / b.checker);
testCase.verifyEqual(ew.median, 1.54, 'RelTol', 0.1);
end

function test_edge_width_motion_blur(testCase)
% motion along x blurs the vertical edges (v, across x) and not the horizontal ones (u)
[I0, ~, b] = board_image(6, [-25 10]);
I = uint8(imfilter(I0, fspecial('motion', 8, 0), 'replicate'));
pts = detect(I, b);
ew = acquisition.calib_edge_width(I, pts, b.dims, b.marker / b.checker);
testCase.verifyGreaterThan(ew.v, 2 * ew.u);
testCase.verifyGreaterThan(ew.p80, 1.5, 'over the capture limit');
end

function test_edge_width_from_reduced_corners(testCase)
% corners from a reduced image (live detection, step 2) give the same width: only the edge direction matters
[I0, ~, b] = board_image(6, [-25 10]);
I = uint8(imgaussfilt(I0, 1.5));
full = acquisition.calib_edge_width(I, detect(I, b), b.dims, b.marker / b.checker);
reduced = detect(I(1:2:end, 1:2:end), b);
reduced = (reduced - 1) * 2 + 1;
ew = acquisition.calib_edge_width(I, reduced, b.dims, b.marker / b.checker);
testCase.verifyEqual(ew.median, full.median, 'AbsTol', 0.1);
end

function test_corner_noise_known_noise(testCase)
% exact corners of a strongly distorted wide-angle view: about 0 without noise, the added noise with noise
b = board_params();
P = project_corners(b, 1.2, [-0.2 0.05], [25 10]);
cn = acquisition.calib_corner_noise(P, b.dims);
testCase.verifyLessThan(cn.sigma, 0.02, 'distortion must drop out');
rng(7);
cn = acquisition.calib_corner_noise(P + 0.1 * randn(size(P)), b.dims);
testCase.verifyEqual(cn.sigma, 0.1, 'RelTol', 0.15);
end

function test_corner_noise_missing_corners(testCase)
% hole of the QR code in the centre of a small board (9 x 12): corners with >= 15 of 24 neighbours are used,
% the noise is still right; a board with fewer than 5 x 5 corners gives NaN
b = board_params();
b.dims = [9 12];
P = project_corners(b, 3, [-0.2 0.05], [20 10]);
[~, ~, row, col] = preproc.cam_corner_grid([], b.dims);
P(row >= 4 & row <= 5 & col >= 5 & col <= 7, :) = NaN; % QR code: central 2 x 2 checkers
rng(5);
cn = acquisition.calib_corner_noise(P + 0.1 * randn(size(P)), b.dims);
testCase.verifyGreaterThanOrEqual(cn.n, 10);
testCase.verifyEqual(cn.sigma, 0.1, 'RelTol', 0.3);
small = board_params();
small.dims = [5 6];
cn = acquisition.calib_corner_noise(project_corners(small, 6, [0 0], [0 0]), small.dims);
testCase.verifyTrue(isnan(cn.sigma));
end

function test_corner_noise_detected_board(testCase)
% detected corners of a blurred, noisy image: near the true error (simulation: within ~10 %)
[I0, truth, b] = board_image(6, [-25 10]);
rng(2);
I = uint8(imgaussfilt(I0, 2) + 10 * randn(size(I0)));
pts = detect(I, b);
ok = ~isnan(pts(:, 1));
e = pts(ok, :) - truth(ok, :);
e = e - mean(e, 1);
true_sigma = sqrt(mean(e(:).^2));
cn = acquisition.calib_corner_noise(pts, b.dims);
testCase.verifyEqual(cn.sigma, true_sigma, 'RelTol', 0.25);
end

function test_charuco_scale_known_marker_size(testCase)
% known marker size: no probe detection, markers scaled to about 60 px
img = zeros(3000, 4000, 'uint8');
testCase.verifyEqual(preproc.cam_charuco_scale(img, 240), 0.25);
testCase.verifyEqual(preproc.cam_charuco_scale(img, 50), 1);
testCase.verifyEqual(preproc.cam_charuco_scale(zeros(1000, 1000, 'uint8'), 240), 1, 'small images unchanged');
end

% -------------------------------------------------------------------------
% Pose of the board
% -------------------------------------------------------------------------

function test_view_tilt_signs(testCase)
% right edge farther from the camera: yaw > 0; bottom edge farther: pitch > 0 (exact camera matrix)
b = board_params();
f_rel = 6;
K = camera_matrix(f_rel);
v = acquisition.calib_view(project_corners(b, f_rel, [0 0], [25 0]), wp_of(b), b.image_size, K);
testCase.verifyEqual(v.yaw, 25, 'AbsTol', 0.5);
testCase.verifyEqual(v.pitch, 0, 'AbsTol', 0.5);
v = acquisition.calib_view(project_corners(b, f_rel, [0 0], [0 -20]), wp_of(b), b.image_size, K);
testCase.verifyEqual(v.pitch, -20, 'AbsTol', 0.5);
v = acquisition.calib_view(project_corners(b, f_rel, [0 0], [-15 30]), wp_of(b), b.image_size, K);
testCase.verifyEqual([v.yaw v.pitch], [-15 30], 'AbsTol', 1);
end

function test_view_focal_estimate(testCase)
% f from one tilted view, for short and long lenses; frontal views give none
b = board_params();
for f_rel = [1.2 6 12]
	rng(1);
	P = project_corners(b, f_rel, [0 0], [20 15]) + 0.1 * randn(prod(b.dims - 1), 2);
	v = acquisition.calib_view(P, wp_of(b), b.image_size, camera_matrix(1.2));
	testCase.verifyEqual(v.f_estimate, f_rel * b.image_size(2), 'RelTol', 0.03, sprintf('f = %.1f W', f_rel));
end
v = acquisition.calib_view(project_corners(b, 6, [0 0], [0 0]), wp_of(b), b.image_size, camera_matrix(1.2));
testCase.verifyTrue(isnan(v.f_estimate));
end

function test_view_mirrored_board(testCase)
% a board seen from behind (corners mirrored on the board) has the same plane: same tilt
b = board_params();
P = project_corners(b, 6, [0 0], [25 10]);
Q = project_corners(b, 6, [0 0], [25 10], true);
K = camera_matrix(6);
v = acquisition.calib_view(P, wp_of(b), b.image_size, K);
w = acquisition.calib_view(Q, wp_of(b), b.image_size, K);
testCase.verifyEqual([w.yaw w.pitch], [v.yaw v.pitch], 'AbsTol', 0.5);
end

% -------------------------------------------------------------------------
% Views taken, decision, status
% -------------------------------------------------------------------------

function test_set_estimated_focal_length(testCase)
% without a lens calibration the tilt of a long lens is right once f was estimated from the views seen
b = board_params();
state = acquisition.calib_view_set('init', b.image_size);
K0 = acquisition.calib_view_set('camera_matrix', state);
testCase.verifyEqual(K0(1, 1), 1.2 * b.image_size(2));
P = project_corners(b, 6, [0 0], [25 0]);
v = acquisition.calib_view(P, wp_of(b), b.image_size, K0);
testCase.verifyLessThan(v.yaw, 10, 'f0 = 1.2 W: tilt of a long lens far too small');
state = acquisition.calib_view_set('add_focal', state, v);
v = acquisition.calib_view(P, wp_of(b), b.image_size, acquisition.calib_view_set('camera_matrix', state));
testCase.verifyEqual(v.yaw, 25, 'AbsTol', 1);
end

function test_set_novelty(testCase)
% shifts below 0.2 image and detection flicker are known views; tilt, shift and distance changes are new
b = board_params();
K = camera_matrix(6);
state = acquisition.calib_view_set('init', b.image_size);
first = acquisition.calib_view(project_corners(b, 6, [0 0], [0 0]), wp_of(b), b.image_size, K);
testCase.verifyTrue(acquisition.calib_view_set('is_new', state, first));
state = acquisition.calib_view_set('add', state, first);
testCase.verifyFalse(acquisition.calib_view_set('is_new', state, first), 'same view');

shifted = acquisition.calib_view(project_corners(b, 6, [0 0], [0 0], false, [0.05 0]), wp_of(b), b.image_size, K);
testCase.verifyFalse(acquisition.calib_view_set('is_new', state, shifted), 'small shift');

P = project_corners(b, 6, [0 0], [0 0]);
rng(4);
P(rand(size(P, 1), 1) < 0.3, :) = NaN; % 30 % of the corners not found
flicker = acquisition.calib_view(P, wp_of(b), b.image_size, K);
testCase.verifyFalse(acquisition.calib_view_set('is_new', state, flicker), 'detection flicker');

tilted = acquisition.calib_view(project_corners(b, 6, [0 0], [-25 0]), wp_of(b), b.image_size, K);
[is_new, reason] = acquisition.calib_view_set('is_new', state, tilted);
testCase.verifyTrue(is_new, 'tilt');
testCase.verifyNotEmpty(strfind(reason, 'New view'));

moved = acquisition.calib_view(project_corners(b, 6, [0 0], [0 0], false, [0.3 0]), wp_of(b), b.image_size, K);
testCase.verifyTrue(acquisition.calib_view_set('is_new', state, moved), 'shift by 0.3 image');

closer = acquisition.calib_view(project_corners(b, 6, [0 0], [0 0], false, [0 0], 0.6), wp_of(b), b.image_size, K);
testCase.verifyTrue(acquisition.calib_view_set('is_new', state, closer), 'distance 0.6 x');
end

function test_set_demo_mode_last_view_only(testCase)
% demo mode: compared with the last view only (returning to the first view is new again)
b = board_params();
K = camera_matrix(6);
state = acquisition.calib_view_set('init', b.image_size);
v1 = acquisition.calib_view(project_corners(b, 6, [0 0], [0 0]), wp_of(b), b.image_size, K);
v2 = acquisition.calib_view(project_corners(b, 6, [0 0], [30 0]), wp_of(b), b.image_size, K);
state = acquisition.calib_view_set('add', state, v1);
state = acquisition.calib_view_set('add', state, v2);
testCase.verifyFalse(acquisition.calib_view_set('is_new', state, v1, false));
testCase.verifyTrue(acquisition.calib_view_set('is_new', state, v1, true));
end

function test_set_status_and_hints(testCase)
% status counts the tilt classes and coverage; the hint names what is missing until the set is complete
b = board_params();
K = camera_matrix(6);
state = acquisition.calib_view_set('init', b.image_size);
lines = acquisition.calib_view_set('status', state);
testCase.verifyEqual(lines{1}, 'Views: 0 | Image covered: 0 %');
testCase.verifyNotEmpty(strfind(lines{3}, 'left edge'));
tilts = [-25 0; 25 0; 0 -25; 0 25];
for k = 1:4
	v = acquisition.calib_view(project_corners(b, 6, [0 0], tilts(k, :)), wp_of(b), b.image_size, K);
	state = acquisition.calib_view_set('add', state, v);
end
lines = acquisition.calib_view_set('status', state);
testCase.verifyEqual(lines{2}, 'Tilted views: left 1, right 1, top 1, bottom 1');
testCase.verifyNotEmpty(strfind(lines{3}, 'Next: hold the board in the'));
% board in every part of the image (small board, 3 x 3 positions + distance), then complete
for sx = [-0.35 0 0.35]
	for sy = [-0.35 0 0.35]
		v = acquisition.calib_view(project_corners(b, 6, [0 0], [0 0], false, [sx sy], 2.5), wp_of(b), b.image_size, K);
		state = acquisition.calib_view_set('add', state, v);
	end
end
lines = acquisition.calib_view_set('status', state);
testCase.verifyEqual(lines{3}, 'Enough views for a calibration');
end

% -------------------------------------------------------------------------
% Helpers
% -------------------------------------------------------------------------

function b = board_params()
b.dims = [14 20];
b.checker = 15;
b.marker = 11;
b.image_size = [1200 1600];
end

function wp = wp_of(b)
% board coordinates of the corners [mm]
wp = preproc.cam_board_corners(b.dims, b.checker);
end

function K = camera_matrix(f_rel)
b = board_params();
f = f_rel * b.image_size(2);
K = [f 0 (b.image_size(2) + 1) / 2; 0 f (b.image_size(1) + 1) / 2; 0 0 1];
end

function P = project_corners(b, f_rel, k, tilt, mirrored, shift, distance_factor)
% exact corners: pinhole camera on the z axis looking along +z, board centre on the axis (shift: fraction of the
% image size), board over 75 % of the image width (distance_factor > 1: farther), tilt [yaw pitch] in deg
% (yaw > 0: right edge farther, pitch > 0: bottom edge farther), radial distortion k
if nargin < 5
	mirrored = false;
end
if nargin < 6
	shift = [0 0];
end
if nargin < 7
	distance_factor = 1;
end
P = helper_board_corners(wp_of(b), (b.dims(2) + 1) * b.checker, b.image_size, f_rel * b.image_size(2), k, ...
	[tilt shift distance_factor], mirrored);
end

function [I, truth, b] = board_image(f_rel, tilt, image_size)
% rendered board (simulate.charuco_image) over 75 % of the image width, tilt as in project_corners
b = board_params();
if nargin > 2
	b.image_size = image_size;
end
W = b.image_size(2);
f = f_rel * W;
Z = f * (b.dims(2) + 1) * b.checker / (0.75 * W);
cam = simulate.camera(ImageSize=b.image_size, FocalLength=f, Position=[0 0 -Z], Target=[0 0 0]);
[~, R] = helper_board_corners(wp_of(b), 1, b.image_size, f, [0 0], [tilt 0 0 1]);
centre = [(b.dims(2) - 2) (b.dims(1) - 2)] * b.checker / 2;
pose = rigidtform3d(R, (-R * [centre 0]')');
[I, truth] = simulate.charuco_image(cam, PatternDims=b.dims, CheckerSize=b.checker, MarkerSize=b.marker, BoardPose=pose);
I = double(I);
end

function pts = detect(I, b)
pts = preproc.cam_detect_charuco(I, b.dims, 'DICT_4X4_1000', b.checker, b.marker, 'black', false);
end
