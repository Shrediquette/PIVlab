function [imagePoints, mirrored, prepared_img] = cam_detect_charuco(img, patternDims, markerFamily, checkerSize, markerSize, originCheckerColor, side, quick, marker_px)
% ChArUco board corners in a camera image. Every ChArUco corner detection of PIVlab uses this function
% (lens calibration, rectification, stereo calibration, board parameters, live camera pose).
%   [imagePoints, mirrored, prepared_img] = preproc.cam_detect_charuco(img, patternDims, markerFamily, ...
%       checkerSize, markerSize, originCheckerColor)
%   [...] = preproc.cam_detect_charuco(..., side)   side = false / true: only the image as it is / mirrored
%   [...] = preproc.cam_detect_charuco(..., side, true)   quick: one detection in the image as given (live
%       camera view: the image is already reduced and contrast-stretched)
%   [...] = preproc.cam_detect_charuco(..., side, false, marker_px)   marker edge length in px when known (live
%       camera view): no probe detection for the scale (preproc.cam_charuco_scale)
% Steps:
% - grey image, contrast stretch (imadjust)
% - high resolution images with large markers are downscaled (markers of about 60 px are detected best,
%   preproc.cam_charuco_scale)
% - a camera behind the light sheet sees the board mirrored (transparent board, or printed on both
%   sides): the board is also detected in the mirrored image
% - blurred images: the board is also detected in the sharpened image (imsharpen). Not always: it can
%   move single corners by several pixels.
% - corners of wrongly decoded markers are removed (preproc.cam_filter_charuco_corners)
% The tries run in this order until at least half of the corners (or 50 corners) are found; a mirrored
% board can not give that many in the image as it is (one large board over two cameras side by side:
% each camera sees only a part of it). The try with the most corners is used.
% imagePoints:  corners in the order of patternWorldPoints (NaN = not detected), in the coordinates of
%               the image as recorded (also when mirrored); [] = nothing found
% mirrored:     true: the board was seen from behind. For a rectification, the board coordinates must
%               then be mirrored (x -> -x) to get an image that is not mirrored against the camera image.
% prepared_img: the image as used for the detection (grey, imadjust, maybe imsharpen; not mirrored)
if nargin < 7 || isempty(side)
    sides = [false true];
else
    sides = logical(side);
end
if nargin < 8
    quick = false;
end
if size(img, 3) > 1
    img = rgb2gray(img);
end
if isfloat(img)
    img = im2uint8(mat2gray(img)); % the detector needs integer images
end
s = 1;
sharpen_tries = false;
if ~quick
    img = imadjust(img);
    if nargin < 9
        marker_px = [];
    end
    s = preproc.cam_charuco_scale(img, marker_px);
    sharpen_tries = [false true];
end
small_img = img;
if s < 1
    small_img = imresize(img, s);
end
n_corners = (patternDims(1) - 1) * (patternDims(2) - 1);
imagePoints = [];
mirrored = false;
prepared_img = img;
n_found = 0;
for sharpen = sharpen_tries
    detect_img = small_img;
    if sharpen
        detect_img = imsharpen(small_img);
    end
    for t = 1:numel(sides)
        try_img = detect_img;
        if sides(t)
            try_img = fliplr(detect_img);
        end
        % no 'RefineCorners': it moved the corners by about 1 px (calibration of synthetic boards)
        p = detectCharucoBoardPoints(try_img, patternDims, markerFamily, checkerSize, markerSize, 'MinMarkerID', 0, ...
            'OriginCheckerColor', originCheckerColor, 'ResolutionPerBit', 16, 'MarkerSizeRange', [0.005 1]);
        p = preproc.cam_filter_charuco_corners(p, patternDims);
        n = nnz(all(~isnan(p), 2));
        if n > n_found
            if sides(t)
                p(:, 1) = size(detect_img, 2) + 1 - p(:, 1); % back to the coordinates of the image as recorded
            end
            imagePoints = (p - 0.5) / s + 0.5; % back to full resolution pixel coordinates
            mirrored = sides(t);
            if sharpen && nargout > 2
                prepared_img = imsharpen(img);
            end
            n_found = n;
        end
        if n_found >= min(0.5 * n_corners, 50)
            return
        end
    end
end
end
