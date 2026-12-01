function T = PIVlab_capture_OPTOcam_2_80_v2_timing(bitmode)
%PIVlab_capture_OPTOcam_2_80_v2_timing  Timing constants of the OPTOcam 2/80 v2 (one place for all callers).
%
%   T = PIVlab_capture_OPTOcam_2_80_v2_timing(bitmode)
%
%   bitmode  8 (Mono8) or 12 (Mono12p)
%   T.blind_time              time between the end of an exposure and the start of the next one [us]: the
%                             camera exposure is set to (trigger period - blind_time)
%   T.cam_delay               trigger -> exposure start [us] (shortest)
%   T.min_allowed_interframe  smallest pulse distance in the GUI [us] (blind_time + cam_delay + 1, as for the 2/80)
%
%   Like the 2/80, the camera exposes one frame per trigger (normal_shutter): the synchronizer sends two
%   triggers per image pair, the laser pulses lie before and after the end of frame 1.
%   Measured in software with the camera's own counters (2026-12-01): the camera ignores a trigger that comes
%   less than 92 us (Mono8, 10-bit conversion) / 117 us (Mono12p, 12-bit conversion) after the end of an
%   exposure; trigger -> exposure start 16 to 20 us. blind_time = that limit + 20 us + a few us margin.
%   To be confirmed with the scope (Line0 = ExposureActive, Line4 = trigger).
if isempty(bitmode) || bitmode ~= 12
	T.blind_time = 115;
else
	T.blind_time = 140;
end
T.cam_delay = 16;
T.min_allowed_interframe = T.blind_time + T.cam_delay + 1;
