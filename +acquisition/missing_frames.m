function [n_missing, first_missing] = missing_frames(frame_times, frame_rate, camera_times)
%Number of frames that are missing in a triggered recording, from the arrival times of the frames on the PC.
%frame_times: arrival time of every received frame (s); frame_rate: trigger rate of the camera (Hz).
%camera_times (optional): camera timestamp of every received frame (s, acquisition.chunk_timestamps). When
%there is one for every frame, the exact check acquisition.missing_frames_camera is used instead.
%A camera that ignores triggers or loses frames delivers fewer frames than triggers: from there on, every
%frame arrives one frame period later than expected, for good.
%Frames never arrive early, only late: the PC sometimes falls behind (USB, Windows) and then catches up, which
%can take several seconds (measured 2026-12-01, OPTOcam 2/80 v2 at 160 fps: up to 185 ms late, nothing lost).
%Therefore:
% - "lag" = arrival time minus the expected time; its lower envelope (earliest arrival within the next
%   2 seconds) removes the short delays;
% - the clocks of synchronizer and PC differ slightly (0.3 frame periods in 40 s were measured): the typical
%   slope of the envelope is removed (a few steps of missing frames do not change it);
% - missing frames = how many frame periods later the frames arrive at the end than at the start. A delay
%   that is caught up later does not count, no matter how slowly it is caught up.
%first_missing: index of the first frame from which on the frames stay at least one period late (empty if
%none is missing). Frames missing within the last 2 seconds (the window) are not counted.
if nargin > 2 && ~isempty(camera_times) && numel(camera_times) == numel(frame_times)
	[n_missing, first_missing] = acquisition.missing_frames_camera(camera_times, frame_rate); %exact
	return
end
n_missing = 0;
first_missing = [];
t = frame_times(:);
n = numel(t);
if ~isfinite(frame_rate) || frame_rate <= 0
	return
end
window = min(max(20,round(2*frame_rate)),floor(n/4)); %short recordings: a smaller window
if window < 2
	return
end
period = 1/frame_rate;
lag = t - (0:n-1)'*period; %one period more with every missing frame
earliest = movmin(lag,[0 window-1]);
earliest = earliest(1:n-window+1); %the last values would use fewer frames
m = numel(earliest);
%clock drift: typical slope of the envelope over one window
if m > window
	slope = median((earliest(1+window:m) - earliest(1:m-window))/window);
else
	slope = 0;
end
level = (earliest - slope*(0:m-1)')/period; %frame periods late, without the drift
start_level = median(level(1:min(window,m)));
end_level = median(level(max(1,m-window+1):m));
n_missing = max(0,round(end_level - start_level));
if n_missing > 0
	%from here on the frames stay at least one period late (a delay that is caught up comes back below)
	first_missing = find(level - start_level < 0.5,1,'last') + 1;
	if isempty(first_missing)
		first_missing = 1;
	end
end
