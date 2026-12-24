function turbulence_show_Callback(~, ~, ~)
%List "Show" of the turbulence statistics panel: the parameter that is displayed as colour map
handles=gui.gethand;
selected=get(handles.turbulence_show,'Value')-1;
if selected==0
	gui.put('displaywhat',1) %vectors only
else
	frames=plot.turbulence_frames;
	if isempty(frames)
		set(handles.turbulence_show,'Value',1)
		gui.custom_msgbox('msg',getappdata(0,'hgui'),'No turbulence statistics','Click "Calculate" first.','modal',{'OK'},'OK');
		return
	end
	quantities=plot.turbulence_quantities(isequal(gui.retr('stereomode'),1));
	gui.put('displaywhat',quantities(selected).id)
	if ~ismember(floor(get(handles.fileselector,'Value')),frames)
		set(handles.fileselector,'Value',frames(end)) %a normal frame is shown: go to the last frame with statistics
	end
end
set(handles.derivchoice,'Value',1) %not the parameter that is displayed
gui.fileselector_Callback
end
