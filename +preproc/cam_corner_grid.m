function [X, Y, row, col] = cam_corner_grid(imagePoints, patternDims)
%CAM_CORNER_GRID ChArUco corners arranged in the grid of inner corners of the board.
%   [X, Y, row, col] = preproc.cam_corner_grid(imagePoints, patternDims)
%   imagePoints  N x 2 corners in the order of preproc.cam_board_corners (and of preproc.cam_detect_charuco),
%                NaN = not found; [] = only row and col
%   patternDims  [rows columns] of checkers
%   X, Y         (rows-1) x (columns-1) image coordinates of the corners, NaN = not found. Neighbouring corners on
%                the board are neighbours in X and Y.
%   row, col     N x 1 position of each corner in X and Y (row along the board's y, col along its x)
wp = preproc.cam_board_corners(patternDims, 1); % corner positions in checkers
row = round(wp(:, 2) - min(wp(:, 2))) + 1;
col = round(wp(:, 1) - min(wp(:, 1))) + 1;
X = NaN(patternDims(1) - 1, patternDims(2) - 1);
Y = X;
if ~isempty(imagePoints)
	idx = sub2ind(size(X), row, col);
	X(idx) = imagePoints(:, 1);
	Y(idx) = imagePoints(:, 2);
end
