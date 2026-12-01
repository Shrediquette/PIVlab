function ROI = PIVlab_capture_OPTOcam_2_80_v2_fit_roi(OPTOcam_vid,ROI)
%PIVlab_capture_OPTOcam_2_80_v2_fit_roi  ROI (0-based [x y w h]) limited to the image size of the camera.
%
%   ROI = PIVlab_capture_OPTOcam_2_80_v2_fit_roi(OPTOcam_vid,ROI)
%
%   With binning 4, PIVlab's full frame is 1936/4 = 484 px wide, but the camera delivers 480 px (width in
%   steps of 8). A ROI that is too wide or too high is cut to the image size (VideoResolution, updated by
%   the binning code of the callers).
try
	resolution = OPTOcam_vid.VideoResolution;
	ROI(3) = min(ROI(3), resolution(1) - ROI(1));
	ROI(4) = min(ROI(4), resolution(2) - ROI(2));
catch %no VideoResolution (simulated camera)
end
