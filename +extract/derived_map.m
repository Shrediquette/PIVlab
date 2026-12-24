function map = derived_map(frame, id, show_message)
%DERIVED_MAP Map of a derived parameter (number id of plot.derivative_calc) for the extraction of data.
%   Calculates the map with the current settings. [] if the frame has no such data, with a message if
%   show_message is true.
plot.derivative_calc(frame,id,0);
derived=gui.retr('derived');
map=[];
if size(derived,1)>=id-1 && size(derived,2)>=frame
	map=derived{id-1,frame};
end
if ~isempty(map) || ~show_message
	return
end
title='No data';
message='This parameter is not available for this frame.';
if id==13
	title='No uncertainty data';
	message='No uncertainty map found for this frame. Re-analyze with ''Compute uncertainty'' enabled.';
elseif id==14 %not in stereo mode (any more)
	title='No w component';
	message='The w component exists only for stereo-PIV results.';
elseif plot.is_turbulence(id)
	title='No turbulence statistics';
	message='This frame has no turbulence statistics. Go to a frame that was made with Plot -> Turbulence statistics.';
end
gui.custom_msgbox('msg',getappdata(0,'hgui'),title,message,'modal',{'OK'},'OK');
end
