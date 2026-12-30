function s = defaults()
%DEFAULTS Default settings of the stereo-PIV specific steps (pivlab.stereo).
%   s = stereo.defaults() returns a struct with the groups
%     s.calibration     stereo.calibrate       (common output grid, corner filter)
%     s.disparity       stereo.measure_disparity (misalignment of the two rectified views)
%     s.reconstruction  stereo.reconstruct     (three velocity components)
%     s.Parallel        true: parallel pool for the disparity measurement and the PIV
%     s.Rust, s.GPU     true: use the Rust version / the graphics card for the disparity measurement if possible
%                       (as in pivlab.analyze)
%   Image pre-processing, PIV, vector validation and smoothing of the two cameras are ordinary
%   PIVlab settings (pivlab.defaults), the same for both cameras.

% common output grid: square pixels, cropped to the overlap of both views
s.calibration.PixelSize = [];               % [mm] per output pixel, [] = pixel size of the finer camera
s.calibration.CornerFilter = true;          % reject wrongly identified board corners (RANSAC)
s.calibration.BoardFromBehind = [];         % [] = automatic: a camera behind the board (opposite side of the
                                            % light sheet) sees it mirrored; [false true] = fixed per camera
% what the two cameras are used for (stereo.camera_use): "auto" = from the geometry of the calibration,
% "stereo" = stereo-PIV (u, v, w; grid = overlap), "fov" = stitched field of view (u, v; grid = both views)
s.calibration.Use = "auto";
s.calibration.StereoMinOverlap = 50;        % [% of the smaller view] stereo-PIV needs this much overlap ...
s.calibration.StereoMinAngle = 10;          % [deg] ... and this angle between the lines of sight

% disparity: PIV between the A images of camera 1 and camera 2 (rectified). The values that the
% Stereo-PIV panel shows come from gui.default_settings (one list of defaults for GUI and scripts).
g = gui.default_settings;
models = stereo.disparity_models;
s.disparity.Pairs = g.analysis.stereo_disp_pairs;   % image pairs used, spread over the series ([] = all,
                                            % 0 = automatic: until the map is accurate to AutoAccuracy)
s.disparity.AutoAccuracy = 0.5;             % [px rms] estimated error of the map (stereo.disparity_uncertainty)
s.disparity.Model = models(g.analysis.stereo_disp_model); % smooth model of the disparity map: "poly2"
                                            % (2nd-order polynomial), "poly1", "projective"
s.disparity.Passes = g.analysis.stereo_disp_passes; % measure again on the corrected images, add the residual
s.disparity.StopThreshold = 0.1;            % [px] stop when the largest residual is smaller
s.disparity.InterrogationArea = [];         % [px] first pass, [] = 1/5 of the smaller image side
if g.analysis.stereo_disp_ia > 0
    s.disparity.InterrogationArea = g.analysis.stereo_disp_ia;
end
s.disparity.PassSize2 = 256;                % [px] second pass
s.disparity.StdevThreshold = g.analysis.stereo_disp_stdev; % validation of the disparity vectors
s.disparity.LocalMedianThreshold = g.analysis.stereo_disp_median;
s.disparity.SmoothFrame = 2;                % smoothn of the map of every image pair
s.disparity.SmoothMean = 5;                 % smoothn of the mean map
s.disparity.MinBackground = true;           % subtract a minimum-intensity background (A images of
                                            % each camera): static features would give wrong peaks
s.disparity.MinBackgroundFrames = 10;       % fewer A images: no background (the minimum would
                                            % remove the particles)
s.disparity.MinBackgroundMaxFrames = 100;   % more A images: this many, spread over the whole recording

% reconstruction (internal image coordinates: x right, y down; W positive away from camera 1 = away from
% the cameras if both are on the same side of the light sheet; the results use the axes of the
% calibration, default y up and w toward camera 1). Any camera arrangement: side by side, above
% each other, on opposite sides of the light sheet.
s.reconstruction.SheetFromDisparity = true; % light sheet position from the disparity (else: on the board)
s.reconstruction.DisparityGradient = true;  % correct the displacements for the varying disparity shift

s.Parallel = false;
s.Rust = true;
s.GPU = false;
end
