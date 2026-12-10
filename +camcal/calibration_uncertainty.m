function u = calibration_uncertainty(K, D, C, imageSize)
%CALIBRATION_UNCERTAINTY Uncertainty of a lens calibration, in quantities that matter for the measurement.
%   u = camcal.calibration_uncertainty(K, D, C, imageSize)
%   K          3x3 [fx 0 cx; 0 fy cy; 0 0 1] (OpenCV layout)
%   D          distortion [k1 k2 p1 p2] or 14 elements (tauX, tauY in 13:14)
%   C          10 x 10 covariance of [fx fy cx cy k1 k2 p1 p2 tauX tauY] (camcal.calibrate_camera)
%   imageSize  [rows cols]
%   u          .focal       standard uncertainty of the focal length, relative (0.01 = 1 %); the larger of fx, fy
%              .principal   standard uncertainty of the principal point [px]; the larger of cx, cy
%              .correction  standard uncertainty of the lens correction [px per coordinate] at the worst point of
%                           the image (grid of 9 x 7 points including the edges and corners): how far a corrected
%                           image point may be off because the distortion is not known better
%              Inf when the calibration images do not determine the parameters.
%   Focal length and principal point matter for 3D (camera pose, stereo); the lens correction matters for every
%   measurement in the image plane.
u.focal = Inf;
u.principal = Inf;
u.correction = Inf;
if isempty(C) || any(~isfinite(C(:)))
	return
end
fx = K(1,1);
fy = K(2,2);
u.focal = max(sqrt(C(1,1)) / fx, sqrt(C(2,2)) / fy);
u.principal = max(sqrt(C(3,3)), sqrt(C(4,4)));
d = zeros(1, 14);
d(1:numel(D)) = D(:)';
p = [fx fy K(1,3) K(2,3) d(1:4) d(13:14)];
[gx, gy] = meshgrid(linspace(1, imageSize(2), 9), linspace(1, imageSize(1), 7));
pts = [gx(:) gy(:)];
% derivative of the distorted position of each ideal image point with respect to the parameters
J = zeros(2 * size(pts, 1), 10);
steps = [1e-6 * [fx fy] 1e-3 1e-3 1e-6 * ones(1, 6)];
for k = 1:10
	if C(k,k) == 0
		continue % fixed parameter
	end
	pp = p;
	pm = p;
	pp(k) = pp(k) + steps(k);
	pm(k) = pm(k) - steps(k);
	J(:, k) = (distorted(pp, pts) - distorted(pm, pts)) / (2 * steps(k));
end
variance = sum((J * C) .* J, 2); % diag(J C J') per coordinate
per_point = sqrt((variance(1:2:end) + variance(2:2:end)) / 2);
u.correction = max(per_point);
end

function q = distorted(p, pts)
%image position (interleaved x, y) of the ideal image points pts with the parameters p
K = [p(1) 0 p(3); 0 p(2) p(4); 0 0 1];
D = zeros(1, 14);
D(1:4) = p(5:8);
D(13:14) = p(9:10);
rays = [(pts(:, 1) - p(3)) / p(1), (pts(:, 2) - p(4)) / p(2), ones(size(pts, 1), 1)];
q = reshape(camcal.project_points(rays, [0 0 0], [0 0 0], K, D)', [], 1);
end
