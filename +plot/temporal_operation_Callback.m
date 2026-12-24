function temporal_operation_Callback(~, ~, type)
%Buttons of the temporal panel. type: 1 = mean, 0 = sum
handles=gui.gethand;
%busy state: with long series (600 stereo pairs: 3.6 s) the window was not redrawn and not locked
gui.toolsavailable(0,'Calculating temporal statistics...');drawnow
if get(handles.append_replace,'Value')==2 %replace all existing
	plot.remove_result_frames
	gui.sliderrange(1)
end
operations={'sum','mean'};
operation=operations{type+1};
if plot.temporal_operation(operation, get(handles.selectedFramesMean,'String'))
	set(handles.fileselector,'Value',get(handles.fileselector,'Max')); %the last new frame
end
gui.sliderdisp(gui.retr('pivlab_axis'))
gui.toolsavailable(1)
end
