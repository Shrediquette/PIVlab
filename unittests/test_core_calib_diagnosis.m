%% Tests for the check of a calibration image set and its result (preproc.cam_diagnose_calibration_geometry,
% camcal.calibration_uncertainty, covariance of camcal.calibrate_camera)
%
% Exact corners of synthetic boards (pinhole camera with radial distortion), no images.
% Background: dev_notes/charuco_auto_capture.md, section 3.
%
% Run with:
%   runtests('unittests/test_core_calib_diagnosis.m')

function tests = test_core_calib_diagnosis
tests = functiontests(localfunctions);
end

function setupOnce(~)
addpath(helper_root());
end

function test_good_set_long_lens(testCase)
% long lens (f = 8 W), boards tilted +/-25 deg both ways and moved over the image: no problem. The old check
% (fixed f = 1.2 W) saw tilt ranges of about 1/7 of the real ones.
s = scene(8);
[ip, wp] = corners(s, good_poses(), 0.05);
[K, D, C] = calibrate(ip, wp, s);
d = preproc.cam_diagnose_calibration_geometry(ip, wp, s.size, K, D, C);
testCase.verifyTrue(d.ok, strjoin(d.message, ' '));
testCase.verifyEqual(d.yawRange, 50, 'AbsTol', 3);
testCase.verifyEqual(d.pitchRange, 50, 'AbsTol', 3);
testCase.verifyGreaterThanOrEqual(d.coverage, 0.8);
testCase.verifyNotEmpty(strfind(d.summary, 'Uncertainty: focal length'));
end

function test_tilt_without_calibration(testCase)
% calibration failed (no K): the focal length is estimated from the tilted images, the tilt ranges are right
s = scene(8);
[ip, wp] = corners(s, good_poses(), 0.05);
d = preproc.cam_diagnose_calibration_geometry(ip, wp, s.size);
testCase.verifyEqual(d.focal_length, 8 * s.size(2), 'RelTol', 0.05);
testCase.verifyEqual([d.yawRange d.pitchRange], [50 50], 'AbsTol', 4);
end

function test_tilt_about_one_axis(testCase)
% boards tilted left/right only: tilt problem, top and bottom named as missing
s = scene(3);
poses = good_poses();
poses(:, 2) = 0; % no pitch
[ip, wp] = corners(s, poses, 0.05);
d = preproc.cam_diagnose_calibration_geometry(ip, wp, s.size);
testCase.verifyEqual(d.primaryCause, 'tilt');
testCase.verifyEqual(d.missingTilts, {'top', 'bottom'});
text = strjoin(d.message, ' ');
testCase.verifyNotEmpty(strfind(text, 'top, bottom edge'));
end

function test_tilt_one_side(testCase)
% boards tilted to one side only (left edge never away): a tilt problem as in the live capture, although the
% range of the tilt (0 to 25 deg) is large enough
s = scene(3);
poses = good_poses();
poses(poses(:, 1) < 0, 1) = 0;
[ip, wp] = corners(s, poses, 0.05);
d = preproc.cam_diagnose_calibration_geometry(ip, wp, s.size);
testCase.verifyEqual(d.primaryCause, 'tilt');
testCase.verifyEqual(d.missingTilts, {'left'});
testCase.verifyGreaterThanOrEqual(d.yawRange, 20);
end

function test_no_roll_needed(testCase)
% no in-plane rotation in the set (good_poses has none) and no roll message
s = scene(3);
[ip, wp] = corners(s, good_poses(), 0.05);
[K, D, C] = calibrate(ip, wp, s);
d = preproc.cam_diagnose_calibration_geometry(ip, wp, s.size, K, D, C);
testCase.verifyTrue(d.ok);
testCase.verifyFalse(isfield(d, 'rollSpread'));
% without a calibration result (calibration failed) never ok
d = preproc.cam_diagnose_calibration_geometry(ip, wp, s.size);
testCase.verifyEqual(d.primaryCause, 'unknown');
testCase.verifyNotEmpty(d.message);
end

function test_coverage(testCase)
% boards only in the centre of the image: coverage problem, the corners of the image named
s = scene(3);
poses = good_poses();
poses = poses(abs(poses(:, 3)) < 0.01 & abs(poses(:, 4)) < 0.01, :); % centred boards only
poses(:, 5) = 1.6; % smaller in the image
[ip, wp] = corners(s, poses, 0.05);
d = preproc.cam_diagnose_calibration_geometry(ip, wp, s.size);
testCase.verifyEqual(d.primaryCause, 'coverage');
testCase.verifyLessThan(d.coverage, 0.8);
testCase.verifyNotEmpty(strfind(strjoin(d.message, ' '), 'top left corner'));
end

function test_covariance_matches_scatter(testCase)
% the uncertainty of fx and k1 from the covariance agrees with the scatter of repeated calibrations with new
% corner noise (Monte Carlo, 20 runs; within 40 %)
s = scene(3);
poses = good_poses();
noise = 0.1;
runs = 20;
fx = zeros(runs, 1);
k1 = zeros(runs, 1);
predicted = zeros(runs, 2);
for r = 1:runs
	rng(r);
	[ip, wp] = corners(s, poses, noise);
	[K, D, C] = calibrate(ip, wp, s);
	fx(r) = K(1,1);
	k1(r) = D(1);
	predicted(r, :) = sqrt([C(1,1) C(5,5)]);
end
testCase.verifyEqual(std(fx), mean(predicted(:, 1)), 'RelTol', 0.4);
testCase.verifyEqual(std(k1), mean(predicted(:, 2)), 'RelTol', 0.4);
end

function test_uncertainty_values(testCase)
% calibration_uncertainty: relative focal length, principal point in px, lens correction in px; Inf -> not
% determined
s = scene(3);
[ip, wp] = corners(s, good_poses(), 0.05);
[K, D, C] = calibrate(ip, wp, s);
u = camcal.calibration_uncertainty(K, D, C, s.size);
testCase.verifyEqual(u.focal, max(sqrt(C(1,1)) / K(1,1), sqrt(C(2,2)) / K(2,2)), 'RelTol', 1e-12);
testCase.verifyLessThan(u.focal, 0.01);
testCase.verifyLessThan(u.correction, 0.1);
testCase.verifyGreaterThan(u.correction, 0);
C(1,1) = Inf;
u = camcal.calibration_uncertainty(K, D, C, s.size);
testCase.verifyEqual([u.focal u.principal u.correction], [Inf Inf Inf]);
end

function test_untilted_set_calibrates_wrongly(testCase)
% frontal boards only, moved over the image: the calibration runs without an error but the focal length is far
% off; the check names the tilt and reports the focal length as not determined
s = scene(3);
poses = good_poses();
poses = poses(poses(:, 1) == 0 & poses(:, 2) == 0, :);
[ip, wp] = corners(s, poses, 0.05);
[K, D, C] = calibrate(ip, wp, s);
d = preproc.cam_diagnose_calibration_geometry(ip, wp, s.size, K, D, C);
testCase.verifyEqual(d.primaryCause, 'tilt');
testCase.verifyEqual(d.missingTilts, {'left', 'right', 'top', 'bottom'});
testCase.verifyTrue(d.uncertainty.focal > 0.01);
testCase.verifyNotEmpty(strfind(strjoin(d.message, ' '), 'Focal length or principal point are poorly determined'));
end

function test_detection(testCase)
% most images with too few corners: detection problem, as before
s = scene(3);
[ip, wp] = corners(s, good_poses(), 0.05);
ip(10:end, :, 2:end) = NaN;
d = preproc.cam_diagnose_calibration_geometry(ip, wp, s.size);
testCase.verifyEqual(d.primaryCause, 'detection');
testCase.verifyFalse(d.ok);
end

% -------------------------------------------------------------------------
% Helpers
% -------------------------------------------------------------------------

function s = scene(f_rel)
s.size = [1200 1600];
s.f = f_rel * s.size(2);
s.k = [-0.1 0.02];
s.dims = [14 20];
s.checker = 15;
end

function poses = good_poses()
% [yaw pitch shift_x shift_y distance_factor]: tilts +/-25 deg about both axes, frontal views, smaller boards in
% the four corners of the image
poses = [0 0 0 0 1; 25 0 0 0 1; -25 0 0 0 1; 0 25 0 0 1; 0 -25 0 0 1; 15 15 0 0 1.2; -15 -15 0 0 1.2;
	0 0 -0.3 -0.3 2; 0 0 0.3 -0.3 2; 0 0 -0.3 0.3 2; 0 0 0.3 0.3 2; 10 -10 0 -0.3 1.8; -10 10 0 0.3 1.8];
end

function [ip, wp] = corners(s, poses, noise)
% corners of the board for each pose (NaN outside the image), Gaussian noise [px]
wp = preproc.cam_board_corners(s.dims, s.checker);
W = s.size(2);
H = s.size(1);
ip = NaN(size(wp, 1), 2, size(poses, 1));
for v = 1:size(poses, 1)
	p = helper_board_corners(wp, (s.dims(2) + 1) * s.checker, s.size, s.f, s.k, poses(v, :)) + noise * randn(size(wp, 1), 2);
	outside = p(:, 1) < 1 | p(:, 1) > W | p(:, 2) < 1 | p(:, 2) > H;
	p(outside, :) = NaN;
	ip(:, :, v) = p;
end
end

function [K, D, C] = calibrate(ip, wp, s)
[~, ~, stats] = camcal.estimate_camera_parameters(ip, wp, s.size);
K = stats.K_opencv;
D = stats.D_full;
C = stats.cov_intrinsics;
end
