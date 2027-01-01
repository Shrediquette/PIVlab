function [selection, message] = phase_selection(str, frames_per_period, last_frame)
%PHASE_SELECTION Sort the selected frames of a periodic flow into their phases.
%   [selection, message] = plot.phase_selection(str, frames_per_period, last_frame)
%   str                selected frames as text, e.g. '1:end', '101:112' or '1:12,25:36'
%   frames_per_period  number of frames of one period (= number of phases)
%   last_frame         the frame that 'end' stands for
%   selection          text for plot.temporal_operation with one row per phase, e.g.
%                      '101:3:112' and 3 frames per period: '101:3:110;102:3:111;103:3:112'
%   message            '' or the reason why there is no selection (selection is '' then)
% The first selected frame is phase 1. The phase follows from the frame number: when frames are left out,
% the frames after the gap keep their phase.
% Used by plot.phase_mean_Callback.
selection='';
message='';
if ~isscalar(frames_per_period) || isnan(frames_per_period) || frames_per_period<1 || mod(frames_per_period,1)~=0
	message='Frames per period must be a positive whole number.';
	return
end
[rows, ~, ok]=misc.parse_frame_selection(str, last_frame);
if ~ok || numel(rows)~=1
	message=['Please enter the frames in one of these ways:' newline '1:end' newline '101:112' newline '1:12,25:36'];
	return
end
frames=unique(rows{1}); %sorted, every frame once
phases=mod(frames-frames(1), frames_per_period)+1;
for phase=1:frames_per_period
	frames_of_phase=frames(phases==phase);
	if isempty(frames_of_phase)
		selection='';
		message=['The selection contains no frame for phase ' int2str(phase) ' of ' int2str(frames_per_period) '.'];
		return
	end
	if phase>1
		selection=[selection ';']; %#ok<AGROW>
	end
	selection=[selection frames_as_text(frames_of_phase, frames_per_period)]; %#ok<AGROW>
end
end

function text=frames_as_text(frames, step)
%[1 4 7 13 16] with the step 3: '1:3:7,13:3:16'
text='';
first=frames(1);
for k=1:numel(frames)
	if k<numel(frames) && frames(k+1)-frames(k)==step
		continue %no gap
	end
	if first==frames(k)
		part=int2str(first);
	else
		part=[int2str(first) ':' int2str(step) ':' int2str(frames(k))];
	end
	if isempty(text)
		text=part;
	else
		text=[text ',' part]; %#ok<AGROW>
	end
	if k<numel(frames)
		first=frames(k+1);
	end
end
end
