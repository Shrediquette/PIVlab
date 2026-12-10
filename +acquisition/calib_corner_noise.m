function result = calib_corner_noise(imagePoints, patternDims)
%CALIB_CORNER_NOISE Precision of the detected ChArUco corners of one image, from the image itself.
%   result = acquisition.calib_corner_noise(imagePoints, patternDims)
%   imagePoints  N x 2 corners (order of preproc.cam_board_corners, NaN = not found), as found by
%                preproc.cam_detect_charuco, i.e. as the camera calibration finds them
%   patternDims  [rows columns] of checkers
%   result       .sigma  corner noise per coordinate [px] (RMS); NaN when no corner has enough neighbours
%                .n      number of corners used
%   Each corner is compared with a quadratic fit (1, u, v, u^2, uv, v^2) of its neighbours in the 5 x 5 corners
%   around it (at least 15 of 24 found: the QR code in the centre of PIVlab's boards leaves a hole); the residual
%   is scaled by the noise of the fitted neighbours. Perspective and lens distortion are smooth
%   over 5 x 5 corners and drop out (a 3 x 3 fit does not: 0.4 px with strong distortion); smooth shifts of all
%   corners cannot be seen. Checked with synthetic boards: within about 10 % of the true corner error from 0.03 to
%   0.3 px, with defocus, motion blur, noise and strong lens distortion (dev_notes/charuco_auto_capture.md).
%   Used by the automatic capture of calibration images (PIVlab_capture_charuco_detector).
result.sigma = NaN;
result.n = 0;
[X, Y] = preproc.cam_corner_grid(imagePoints, patternDims);
[rows, cols] = size(X);
half = 2;
[du, dv] = meshgrid(-half:half, -half:half);
du = du(:);
dv = dv(:);
neighbour = ~(du == 0 & dv == 0);
du = du(neighbour);
dv = dv(neighbour);
A = [ones(numel(du), 1), du, dv, du.^2, du .* dv, dv.^2];
res = zeros(2 * rows * cols, 1);
n = 0;
for i = 1 + half:rows - half
	for j = 1 + half:cols - half
		if isnan(X(i, j))
			continue
		end
		idx = sub2ind([rows cols], i + dv, j + du);
		found = ~isnan(X(idx));
		if nnz(found) < 15
			continue
		end
		As = A(found, :);
		G = (As' * As) \ As';
		weights = G(1, :); % fitted value at the centre = weights * neighbours
		factor = sqrt(1 + sum(weights.^2)); % residual = own noise + noise of the prediction
		res(2 * n + 1) = (X(i, j) - weights * X(idx(found))) / factor;
		res(2 * n + 2) = (Y(i, j) - weights * Y(idx(found))) / factor;
		n = n + 1;
	end
end
if n == 0
	return
end
res = res(1:2 * n);
result.sigma = sqrt(mean(res.^2));
result.n = n;
