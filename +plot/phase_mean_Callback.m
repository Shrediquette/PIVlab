function phase_mean_Callback(~,~,~)
%Button "Calculate phase mean": one mean frame per phase of a periodic flow, from the selected frames
handles=gui.gethand;
resultslist=gui.retr('resultslist');
ismean=gui.retr('ismean');
if isempty(ismean)
	ismean=zeros(size(resultslist,2),1);
end
selected_frames=get(handles.selectedFramesMean,'String');
frames_per_period=str2double(get(handles.frames_per_period,'String'));
[phases, message]=plot.phase_selection(selected_frames, frames_per_period, find(ismean==0,1,'last'));
if ~isempty(message)
	gui.custom_msgbox('error',getappdata(0,'hgui'),'Phase average',message,'modal');
	return
end
%the mean with one row per phase (it reads the text field)
set(handles.selectedFramesMean,'String',phases);
plot.temporal_operation_Callback([],[],1)
set(handles.selectedFramesMean,'String',selected_frames);
