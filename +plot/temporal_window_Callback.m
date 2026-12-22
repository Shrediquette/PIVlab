function temporal_window_Callback(hObject, ~, ~)
% Check the temporal window: a number >= 0, e.g. 0 (no temporal smoothing), 0.1, 0.5, 1, 2.
% The value is the number of neighbouring frames averaged on EACH side of the current
% frame (half-width), so e.g. "1" averages the current frame with the previous and next
% one. Values between the integers reduce the weight of the outermost frames
% (plot.temporal_weights).
misc.check_comma(hObject)
h=str2double(get(hObject,'String'));
if ~isfinite(h) || h<0
	set(hObject,'String','2'); %fall back to the default for empty/invalid input
end

end
