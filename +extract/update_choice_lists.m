function update_choice_lists(handles)
% Fills the lists of what to extract along a poly-line (extraction_choice) and from an area
% (extraction_choice_area) with the units of the current calibration. Stereo-PIV: one more item at
% the end of each list, the w component (poly-line item 14, area item 12; the magnitude is then 3D).
% If the session has turbulence statistics (plot.turbulence_quantities), these follow at the end.
% extract.selected_id gives the number of the selected entry (plot.derivative_calc; 101 = tangent,
% 102 = normal velocity).
% A list item wanted by loaded settings is selected afterwards (gui.apply_pending_popup).
if nargin < 1
	handles=gui.gethand;
end
units=gui.unit_texts;
velocity_unit=units.velocity;
time_unit=units.time;
area_items={['Vorticity in 1/' time_unit];['Magnitude in ' velocity_unit];['u component in ' velocity_unit];['v component in ' velocity_unit];['Divergence in 1/' time_unit];['Q criterion in 1/' time_unit '^2'];['Shear rate in 1/' time_unit];['Strain rate in 1/' time_unit];'Vector direction in degrees';'Correlation coefficient';['Uncertainty in ' velocity_unit]};
line_items=[area_items;{['Tangent velocity in ' velocity_unit];['Normal velocity in ' velocity_unit]}]; % <-- Kozlov N.
area_ids=[2:9 11:13];
line_ids=[area_ids 101 102];
stereo_mode=isequal(gui.retr('stereomode'),1);
if stereo_mode
	area_items{end+1,1}=['w component in ' velocity_unit];
	line_items{end+1,1}=['w component in ' velocity_unit];
	area_ids(end+1)=14;
	line_ids(end+1)=14;
end
if ~isempty(plot.turbulence_frames)
	quantities=plot.turbulence_quantities(stereo_mode, velocity_unit);
	area_items=[area_items;{quantities.label}'];
	line_items=[line_items;{quantities.label}'];
	area_ids=[area_ids quantities.id];
	line_ids=[line_ids quantities.id];
end
set_list(handles.extraction_choice,line_items,line_ids);
set_list(handles.extraction_choice_area,area_items,area_ids);
end

function set_list(control,items,ids)
set(control,'String',items);
setappdata(control,'ids',ids);
if get(control,'Value')>numel(items) %w component chosen, back in 2D mode
	set(control,'Value',1);
end
gui.apply_pending_popup(control) %item wanted by a loaded session
end
