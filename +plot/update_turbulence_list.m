function update_turbulence_list(handles)
%UPDATE_TURBULENCE_LIST Fills the list "Show" of the turbulence statistics panel with the units of the
%   current calibration (stereo-PIV: also the quantities with w) and selects what is displayed.
if nargin<1
	handles=gui.gethand;
end
units=gui.unit_texts;
quantities=plot.turbulence_quantities(isequal(gui.retr('stereomode'),1), units.velocity);
selected=find([quantities.id]==gui.retr('displaywhat'),1);
if isempty(selected)
	selected=0; %something else is displayed
end
set(handles.turbulence_show, 'Value',1) %the new list can be shorter
set(handles.turbulence_show, 'String',[{'Vectors only'} {quantities.label}], 'Value',selected+1)
set(handles.turbulence_reference_text, 'String',['Reference velocity (' units.velocity ')'])
end
