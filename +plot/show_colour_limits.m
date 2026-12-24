function show_colour_limits(handles)
%SHOW_COLOUR_LIMITS The colour limits of the turbulence statistics panel show the settings of the panel
%   "Derive Parameters" (autoscaler, mapscale_min, mapscale_max).
set(handles.autoscaler2,'Value',get(handles.autoscaler,'Value'))
set(handles.mapscale_min2,'String',get(handles.mapscale_min,'String'))
set(handles.mapscale_max2,'String',get(handles.mapscale_max,'String'))
end
