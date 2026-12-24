function remove_temporal_frame_Callback (~,~,~)
%Removes the displayed frame if it was made by a temporal operation (mean, sum, turbulence statistics)
handles=gui.gethand;
ismean=gui.retr('ismean');
currentframe=floor(get(handles.fileselector, 'value'));
if numel(ismean)<currentframe || ismean(currentframe)~=1 %ismean can be shorter (frames without result)
	gui.custom_msgbox('warn',getappdata(0,'hgui'),'Notice','You can only delete frames containing derived temporal parameters.','modal');
	return
end
plot.remove_result_frames(currentframe);
set(handles.fileselector, 'value', max(1,currentframe-1)); %before the range of the slider gets shorter
gui.sliderrange(0)
gui.fileselector_Callback
end
