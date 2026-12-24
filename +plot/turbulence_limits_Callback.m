function turbulence_limits_Callback(~, ~, ~)
%Colour limits in the turbulence statistics panel: the same settings as in "Derive Parameters"
handles=gui.gethand;
misc.check_comma(handles.mapscale_min2)
misc.check_comma(handles.mapscale_max2)
set(handles.autoscaler,'Value',get(handles.autoscaler2,'Value'))
set(handles.mapscale_min,'String',get(handles.mapscale_min2,'String'))
set(handles.mapscale_max,'String',get(handles.mapscale_max2,'String'))
gui.update_dependent_controls(handles) %limits only editable without autoscale
gui.fileselector_Callback
end
