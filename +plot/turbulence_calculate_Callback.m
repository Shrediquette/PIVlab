function turbulence_calculate_Callback(~, ~, ~)
%Button "Calculate" of the turbulence statistics panel: appends one frame (one per row of the frame
%selection) with the mean velocity and the statistics of the fluctuations, and shows it
handles=gui.gethand;
gui.toolsavailable(0,'Calculating turbulence statistics...');drawnow
if plot.temporal_operation('turbulence', get(handles.selectedFramesTurbulence,'String'))
	if ~plot.is_turbulence(gui.retr('displaywhat')) %a turbulence parameter that is shown already stays
		quantities=plot.turbulence_quantities(false);
		gui.put('displaywhat',quantities(1).id)
	end
	set(handles.derivchoice,'Value',1) %not the parameter that is displayed
	plot.update_turbulence_list(handles)
	set(handles.fileselector,'Value',get(handles.fileselector,'Max')); %the last new frame
end
gui.sliderdisp(gui.retr('pivlab_axis'))
gui.toolsavailable(1)
end
