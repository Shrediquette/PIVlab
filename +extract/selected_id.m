function id = selected_id(control)
%SELECTED_ID Number of the quantity selected in one of the extraction lists (extraction_choice for lines,
%   extraction_choice_area for areas): number of plot.derivative_calc, 101 = tangent, 102 = normal
%   velocity. The numbers belong to the list entries (extract.update_choice_lists).
ids=getappdata(control,'ids');
if isempty(ids) %the panel was not opened yet
	extract.update_choice_lists
	ids=getappdata(control,'ids');
end
id=ids(get(control,'Value'));
end
