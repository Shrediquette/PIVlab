function view = calib_view(imagePoints, worldPoints, imageSize, K)
%CALIB_VIEW Orientation, position and size of a ChArUco board in one camera image, for the automatic capture of
%calibration images and the check of a calibration image set (preproc.cam_diagnose_calibration_geometry).
%   view = acquisition.calib_view(imagePoints, worldPoints, imageSize, K)
%   imagePoints  N x 2 corners in full image pixels (NaN = not found)
%   worldPoints  N x 2 their board coordinates [mm] (e.g. preproc.cam_board_corners); any orientation or
%                mirroring of the board coordinates gives the same result
%   imageSize    [height width]
%   K            3 x 3 camera matrix: of the lens calibration, or [f 0 cx; 0 f cy; 0 0 1] with an estimated f
%                (acquisition.calib_view_set('camera_matrix', ...))
%   view         .ok          false: fewer than 8 corners (other fields NaN)
%                .yaw         tilt about the vertical axis [deg], > 0: right edge of the board farther from the camera
%                .pitch       tilt about the horizontal axis [deg], > 0: bottom edge farther from the camera
%                .x, .y       centre of the corners found, as a fraction of the image width / height
%                .px_per_mm   scale of the board in the image at that centre [px/mm] (distance of the board)
%                .foreshortening  tilt from the foreshortening of the checkers alone [deg] (needs no f; relative
%                             to the viewing direction, not to the optical axis)
%                .f_estimate  focal length [px] from this view alone (principal point at the image centre,
%                             square pixels), NaN for views with less than 10 deg foreshortening
%                .corners     the corners found (M x 2)
%   The board normal comes from the homography board -> image and K. With a wrong focal length the tilt is
%   wrong by about f / f_true (tan(tilt) scales): long lenses need the estimated f (dev_notes/charuco_auto_capture.md).
%   The f estimate uses the two constraints of a plane on the camera matrix (Zhang): with H centred on the
%   principal point, (h11 h12 + h21 h22) / f^2 + h31 h32 = 0 and (h11^2 + h21^2 - h12^2 - h22^2) / f^2 +
%   h31^2 - h32^2 = 0, least squares for 1 / f^2.
%   A board seen from behind (mirrored) needs no special treatment: the plane is the same.
view.ok = false;
view.yaw = NaN;
view.pitch = NaN;
view.x = NaN;
view.y = NaN;
view.px_per_mm = NaN;
view.foreshortening = NaN;
view.f_estimate = NaN;
view.corners = zeros(0, 2);
if isempty(imagePoints)
	return
end
valid = all(~isnan(imagePoints), 2);
if nnz(valid) < 8
	return
end
pts = imagePoints(valid, :);
try
	A = fitgeotform2d(worldPoints(valid, :), pts, 'projective').A; % [u v w]' = A * [x y 1]'
catch
	return
end
view.corners = pts;
height = imageSize(1);
width = imageSize(2);

% position and size: centre of the corners found, scale there (Jacobian of the homography)
centre = mean(pts, 1);
view.x = centre(1) / width;
view.y = centre(2) / height;
w = A \ [centre 1]';
w = w / w(3);
q = A * w;
J = (A(1:2, 1:2) * q(3) - q(1:2) * A(3, 1:2)) / q(3)^2;
view.px_per_mm = sqrt(abs(det(J)));
sv = svd(J);
view.foreshortening = acosd(min(1, sv(2) / sv(1)));

% board normal from K^-1 * A = lambda * [r1 r2 t]
M = K \ A;
lambda = 2 / (norm(M(:, 1)) + norm(M(:, 2)));
r1 = M(:, 1) * lambda;
r2 = M(:, 2) * lambda;
R = [r1 r2 cross(r1, r2)];
[U, ~, V] = svd(R);
R = U * V';
normal = R(:, 3);
if normal(3) > 0
	normal = -normal; % towards the camera (the camera looks along +z)
end
view.yaw = atan2d(normal(1), -normal(3));
view.pitch = atan2d(normal(2), -normal(3));

% focal length from this view (principal point at the image centre)
if view.foreshortening >= 10
	Hc = [1 0 -(width + 1) / 2; 0 1 -(height + 1) / 2; 0 0 1] * A;
	a = [Hc(1, 1) * Hc(1, 2) + Hc(2, 1) * Hc(2, 2); Hc(1, 1)^2 + Hc(2, 1)^2 - Hc(1, 2)^2 - Hc(2, 2)^2];
	b = [Hc(3, 1) * Hc(3, 2); Hc(3, 1)^2 - Hc(3, 2)^2];
	inv_f2 = -(a' * b) / (a' * a);
	if inv_f2 > 0
		view.f_estimate = 1 / sqrt(inv_f2);
	end
end
view.ok = true;
