function [P, R] = helper_board_corners(wp, board_width, image_size, f, k, pose, mirrored)
%HELPER_BOARD_CORNERS Exact image positions of the corners of a board (tests of the calibration image checks).
%   [P, R] = helper_board_corners(wp, board_width, image_size, f, k, pose)
%   [P, R] = helper_board_corners(..., mirrored)
%   wp          N x 2 board coordinates of the corners [mm]; the board centre is the middle of their extent
%   board_width width [mm] that fills 75 % of the image width at distance factor 1
%   image_size  [height width], f focal length [px], k radial distortion [k1 k2]
%   pose        [yaw pitch shift_x shift_y distance_factor]: tilt in deg (yaw > 0: right edge farther, pitch > 0:
%               bottom edge farther), shift of the board centre as a fraction of the image width / height,
%               distance_factor > 1: farther
%   mirrored    true: board seen from behind (corner positions mirrored on the board)
%   P           N x 2 corners (camcal.project_points: principal point at the image centre)
%   R           rotation of the board (board -> camera)
if nargin < 7
	mirrored = false;
end
W = image_size(2);
H = image_size(1);
Z = pose(5) * f * board_width / (0.75 * W);
centre = (max(wp, [], 1) + min(wp, [], 1)) / 2;
wp = wp - centre;
if mirrored
	wp(:, 1) = -wp(:, 1);
end
yaw = pose(1);
pitch = pose(2);
Ry = [cosd(yaw) 0 -sind(yaw); 0 1 0; sind(yaw) 0 cosd(yaw)]; % yaw > 0: x > 0 moves away (+z)
Rx = [1 0 0; 0 cosd(pitch) -sind(pitch); 0 sind(pitch) cosd(pitch)]; % pitch > 0: y > 0 (down) moves away
R = Ry * Rx;
t = [pose(3) * W * Z / f, pose(4) * H * Z / f, Z];
K = [f 0 (W + 1) / 2; 0 f (H + 1) / 2; 0 0 1];
P = camcal.project_points([wp, zeros(size(wp, 1), 1)], camcal.matrix_to_rotvec(R), t, K, [k(1) k(2) 0 0]);
end
