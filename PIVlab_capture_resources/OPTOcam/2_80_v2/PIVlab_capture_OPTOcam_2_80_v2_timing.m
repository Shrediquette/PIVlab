function T = PIVlab_capture_OPTOcam_2_80_v2_timing(bitmode,frame_rate)
%PIVlab_capture_OPTOcam_2_80_v2_timing  Timing constants of the OPTOcam 2/80 v2 (one place for all callers).
%
%   T = PIVlab_capture_OPTOcam_2_80_v2_timing(bitmode)
%   T = PIVlab_capture_OPTOcam_2_80_v2_timing(bitmode,frame_rate)
%
%   bitmode     8 (Mono8) or 12 (Mono12p)
%   frame_rate  trigger rate of the camera (frames/s), for T.exposure_set
%   T.blind_time              time between the end of an exposure and the start of the next one [us]: the
%                             camera exposure is set to (trigger period - blind_time)
%   T.exposure_set            ExposureTime of the PIV capture [us] (whole us; only with frame_rate)
%   T.cam_delay               trigger -> exposure start [us] (shortest)
%   T.cam_delay_max           trigger -> exposure start [us] (longest, rounded up to whole us)
%   T.exposure_short          the exposure ends this much earlier than ExposureTime says [us]
%   T.min_allowed_interframe  smallest pulse distance in the GUI [us] (blind_time + cam_delay + 1, as for the 2/80)
%
%   Like the 2/80, the camera exposes one frame per trigger (normal_shutter): the synchronizer sends two
%   triggers per image pair, the laser pulses lie before and after the end of frame 1. Laser pulse 1 has to
%   end before frame 1 ends (cam_delay + exposure_set - exposure_short after trigger 1), pulse 2 has to start
%   after frame 2 starts (cam_delay_max after trigger 2), see PIVlab_calc_oltsync_timings.
%   Measured with the scope (2026-12-02, Line4 = trigger, Line0 = ExposureActive, full frame, n = 1000), with
%   TriggerMode 'mvLowLatency' (set in PIVlab_capture_OPTOcam_2_80_v2_synced_start):
%   - trigger -> exposure start 9.1 ... 10.1 us (mean 9.6) in 8 and 12 bit
%     (TriggerMode 'On': 9.1 ... 15.1 us in 8 bit, 9.1 ... 16.1 us in 12 bit)
%   - longest exposure without skipped triggers: 8 bit at 160 Hz 6144 us (period - 106 us), 12 bit at 100 Hz
%     9868 us (period - 132 us); blind_time = that + 1 us margin ('On': 114 / 141 us)
%   - with the old pulse placement (end of pulse 1 = trigger + 9 us + ExposureTime, start of pulse 2 =
%     trigger 2 + 9 us) at 100 % laser energy, pulse 1 ended 1 ... 1.5 us after frame 1 and pulse 2 started
%     0 ... 0.5 us before frame 2 (ExposureActive 6141 us long at ExposureTime 6143 us) -> exposure_short = 2,
%     cam_delay_max = 11
if isempty(bitmode) || bitmode ~= 12
	T.blind_time = 107;
else
	T.blind_time = 133;
end
T.cam_delay = 9;
T.cam_delay_max = 11;
T.exposure_short = 2;
T.min_allowed_interframe = T.blind_time + T.cam_delay + 1;
if nargin > 1
	T.exposure_set = floor(1e6/frame_rate - T.blind_time);
end
