function turbulence_reference_Callback(hObject, ~, ~)
%Reference velocity of the turbulence intensity: empty = local mean velocity
misc.check_comma(hObject)
if isnan(str2double(get(hObject,'String')))
	set(hObject,'String','')
end
if gui.retr('displaywhat')==16
	gui.fileselector_Callback
end
end
