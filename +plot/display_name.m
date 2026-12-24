function name = display_name(id)
%DISPLAY_NAME Name with unit of a derived parameter (number id of plot.derivative_calc), for the colour bar
%   and the click readout.
if plot.is_turbulence(id)
	units=gui.unit_texts;
	quantities=plot.turbulence_quantities(true, units.velocity);
	name=quantities([quantities.id]==id).label;
	return
end
handles=gui.gethand;
names=get(handles.derivchoice,'String');
if ~iscell(names) || numel(names)<id %user hasn't visited the derived panel before (or a stereo session added the w component)
	plot.update_derivchoice_list(handles)
	names=get(handles.derivchoice,'String');
end
name=names{id};
end
