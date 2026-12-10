function diag = cam_diagnose_calibration_geometry(imagePoints, worldPoints, imageSize, K, D, C)
% CAM_DIAGNOSE_CALIBRATION_GEOMETRY  Check a ChArUco calibration image set and its result.
%
%   diag = cam_diagnose_calibration_geometry(imagePoints, worldPoints, imageSize)
%   diag = cam_diagnose_calibration_geometry(imagePoints, worldPoints, imageSize, K, D, C)
%
% Inputs:
%   imagePoints - M x 2 x numViews detected corners (NaN = missing)
%   worldPoints - M x 2 planar board coordinates (mm)
%   imageSize   - [height width]
%   K, D, C     - result of the calibration (optional, all three): K [fx 0 cx; 0 fy cy; 0 0 1] (OpenCV
%                 layout), distortion D, covariance C of [fx fy cx cy k1 k2 p1 p2 tauX tauY]
%                 (camcal.calibrate_camera). Without them
%                 (calibration failed) the focal length is estimated from the tilted views themselves, and the
%                 result is never ok (primaryCause 'unknown' when no other problem is found).
%
% Checks (dev_notes/charuco_auto_capture.md):
%   detection   - too few corners in more than half of the images, or fewer than 3 usable images
%   tilt        - views with the left, right, top and bottom edge of the board turned away from the camera by
%                 >= 20 deg (the tilt classes of acquisition.calib_view_set, as in the live capture). Tilted boards
%                 determine focal length and principal point. The tilt is computed with the focal length of
%                 the calibration (a fixed guess would scale tan(tilt) by f_guess / f: long lenses looked
%                 untilted). Rotation of the board in its own plane is not checked: it leaves the plane the
%                 same and adds no information on the camera.
%   coverage    - part of the image with corners (acquisition.calib_view_set: cells, 6 across, >= 3 corners):
%                 >= 80 %. The lens distortion is only determined where corners were seen.
%   uncertainty - with C: focal length (relative), principal point (px) and lens correction (px, worst point of
%                 the image), camcal.calibration_uncertainty. Too large: focal length > 1 %, principal point
%                 > 1 % of the image width, lens correction > 0.3 px.
%
% Output struct:
%   primaryCause  'detection', 'tilt', 'coverage', 'uncertainty', 'unknown' (first problem found) or 'ok'
%   ok            true: no problem found
%   message       cell array of lines: the problems and what to do (empty when ok)
%   summary       line with the uncertainties ('' without C)
%   missingTilts  edges of the board never turned away ({'left', 'right', 'top', 'bottom'}, empty when all seen)
%   validPerView, weakViews, yawRange, pitchRange (deg, range over the images), coverage (fraction), uncertainty
%   (camcal.calibration_uncertainty, [] without C), focal_length (px, used for the tilt)

COVERAGE_MIN       = 0.8;  % fraction of the image cells
FOCAL_REL_MAX      = 0.01;
PRINCIPAL_REL_MAX  = 0.01; % of the image width
CORRECTION_MAX     = 0.3;  % px; a good set gives about the corner noise (0.02-0.1 px), boards only in the centre 50 times more
WEAK_VIEW_FRACTION = 0.25; % a view is "weak" below this fraction of the corners
MIN_WEAK_POINTS    = 6;    % ...but never with at least this many points

if nargin < 4
	K = [];
	D = [];
	C = [];
end
numViews  = size(imagePoints, 3);
expectedCorners = size(worldPoints, 1);

diag = struct();
diag.primaryCause = 'ok';
diag.ok = true;
diag.message = {};
diag.summary = '';
diag.yawRange = NaN;
diag.pitchRange = NaN;
diag.missingTilts = {};
diag.coverage = NaN;
diag.uncertainty = [];
diag.focal_length = NaN;

% ---- 1. Detection
validPerView = squeeze(sum(~isnan(imagePoints(:,1,:)) & ~isnan(imagePoints(:,2,:)), 1));
validPerView = validPerView(:)';
weakThresh   = max(MIN_WEAK_POINTS, WEAK_VIEW_FRACTION * expectedCorners);
weakViews    = find(validPerView < weakThresh);
diag.validPerView = validPerView;
diag.weakViews    = weakViews;
if numel(weakViews) > numViews/2 || numViews - numel(weakViews) < 3
	diag.primaryCause = 'detection';
	diag.ok = false;
	diag.message = detection_message(weakViews, validPerView, expectedCorners);
	return
end

% ---- 2. Tilt of the boards with the focal length of the calibration (or estimated from the views), and image
% coverage: the same view set as the automatic capture (acquisition.calib_view_set)
state = acquisition.calib_view_set('init', imageSize);
if isempty(K)
	for v = 1:numViews
		state = acquisition.calib_view_set('add_focal', state, acquisition.calib_view(imagePoints(:,:,v), worldPoints, imageSize, eye(3)));
	end
	K = acquisition.calib_view_set('camera_matrix', state);
	failed = true;
else
	failed = false;
end
diag.focal_length = mean([K(1,1) K(2,2)]);
yaw = NaN(1, numViews);
pitch = NaN(1, numViews);
for v = 1:numViews
	view = acquisition.calib_view(imagePoints(:,:,v), worldPoints, imageSize, K);
	if view.ok
		state = acquisition.calib_view_set('add', state, view);
		if validPerView(v) >= weakThresh
			yaw(v) = view.yaw;
			pitch(v) = view.pitch;
		end
	end
end
diag.yawRange = max(yaw) - min(yaw);
diag.pitchRange = max(pitch) - min(pitch);
diag.missingTilts = acquisition.calib_view_set('missing_tilts', state);
diag.coverage = acquisition.calib_view_set('coverage', state);

% ---- 3. Uncertainty of the result
if ~isempty(C)
	u = camcal.calibration_uncertainty(K, D, C, imageSize);
	diag.uncertainty = u;
	diag.summary = sprintf('Uncertainty: focal length %s, principal point %s, lens correction %s', ...
		format_value(100 * u.focal, '%.2f %%'), format_value(u.principal, '%.1f px'), format_value(u.correction, '%.2f px'));
end

% ---- Problems and what to do; primaryCause: the first one
lines = {};
if ~isempty(diag.missingTilts)
	diag = problem(diag, 'tilt');
	lines{end+1} = ['The boards are not tilted enough. Add images with the ' strjoin(diag.missingTilts, ', ') ...
		' edge of the board turned away from the camera by 20 deg or more.'];
end
if diag.coverage < COVERAGE_MIN
	diag = problem(diag, 'coverage');
	lines{end+1} = sprintf('Corners cover only %d %% of the image; missing: %s. Add images with the board there.', ...
		round(100 * diag.coverage), strjoin(acquisition.calib_view_set('empty_parts', state), ', '));
end
if ~isempty(diag.uncertainty)
	u = diag.uncertainty;
	if u.focal > FOCAL_REL_MAX || u.principal > PRINCIPAL_REL_MAX * imageSize(2)
		diag = problem(diag, 'uncertainty');
		lines{end+1} = 'Focal length or principal point are poorly determined: add images with more strongly tilted boards.';
	end
	if u.correction > CORRECTION_MAX
		diag = problem(diag, 'uncertainty');
		lines{end+1} = 'The lens correction is poorly determined: add images with corners near the edges and corners of the image.';
	end
end
if failed && diag.ok
	diag = problem(diag, 'unknown');
	lines{end+1} = 'The calibration images do not determine the camera. Add images with boards tilted in other directions and at other positions in the image.';
end
diag.message = lines(:);
end

% ============================================================
function diag = problem(diag, cause)
if diag.ok
	diag.primaryCause = cause;
	diag.ok = false;
end
end

function msg = detection_message(weakViews, validPerView, expectedCorners)
parts = cell(1, numel(weakViews));
for i = 1:numel(weakViews)
	parts{i} = sprintf('#%d (%d/%d)', weakViews(i), validPerView(weakViews(i)), expectedCorners);
end
msg = { 'Too few ChArUco corners were detected.'; '';
	['Weak images: ' strjoin(parts, ', ') '.']; '';
	['Check focus, lighting and glare, and that the board parameters (rows, columns, ' ...
	'checker/marker size, dictionary and origin colour) match the printed board. ' ...
	'Then remove the weak images or re-capture them.'] };
end

function s = format_value(value, fmt)
if isfinite(value)
	s = sprintf(fmt, value);
else
	s = 'not determined';
end
end
