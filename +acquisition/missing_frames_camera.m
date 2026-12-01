function [n_missing, first_missing] = missing_frames_camera(camera_times, frame_rate)
%Number of frames that are missing in a triggered recording, from the timestamps the camera wrote into every
%frame (exact: delays on the PC do not matter).
%camera_times: camera timestamp of every received frame (s); frame_rate: trigger rate of the camera (Hz).
%A frame that is missing (trigger ignored or frame lost) leaves a gap of two or more trigger periods.
%first_missing: index of the first frame that comes after a missing frame (empty if none is missing).
n_missing = 0;
first_missing = [];
t = camera_times(:);
if numel(t) < 2 || ~isfinite(frame_rate) || frame_rate <= 0
	return
end
gaps = round(diff(t)*frame_rate) - 1; %frames missing between frame i and i+1
gaps(gaps < 0) = 0;
n_missing = sum(gaps);
if n_missing > 0
	first_missing = find(gaps > 0,1) + 1;
end
