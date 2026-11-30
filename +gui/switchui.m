function switchui (who)
handles=guihandles(getappdata(0,'hgui')); %#ok<*NASGU>
if get(handles.zoomon,'Value')==1
	set(handles.zoomon,'Value',0);
	gui.zoomon_Callback(handles.zoomon)
end
if get(handles.panon,'Value')==1
	set(handles.panon,'Value',0);
	gui.panon_Callback(handles.panon)
end
%the residual map of the stereo based validation panel is only shown while that panel is open
residual_map_shown = validate.residual_map_shown(handles);
turnoff=findobj('-regexp','Tag','multip');
set(turnoff, 'visible', 'off');
turnon=findobj('-regexp','Tag',who);
set(turnon, 'visible', 'on');
if strcmp(who,'multip25') %mask panel is active --> enable mask editing
	set(handles.mask_edit_mode,'Value',1)
	gui.sliderdisp(gui.retr('pivlab_axis'));

else
	set(handles.mask_edit_mode,'Value',2)
end
%% Force low energy mode OFF whenever the Image Acquisition panel is shown
if strcmp(who,'multip24')
	if isfield(handles,'ac_low_energy_mode') && get(handles.ac_low_energy_mode,'Value')==1
		set(handles.ac_low_energy_mode,'Value',0);
		acquisition.low_energy_mode_Callback(handles.ac_low_energy_mode);
	end
end
%% Display / Hide mode buttons when Input Data panel is active
if ~strcmp(who,'multip01')
	delete(findobj(getappdata(0,'hgui'),'Tag','mode_btn_basic'));
	delete(findobj(getappdata(0,'hgui'),'Tag','mode_btn_advanced'));
elseif strcmp(who,'multip01')
	gui.select_in_image_list %the image shown: not selected while the list was hidden
	resultslist=gui.retr('resultslist');
	currentframe=floor(get(handles.fileselector, 'value'));
	if isempty(resultslist)
		gui.show_mode_overlay
	end
end
if residual_map_shown && ~strcmp(who,'multip32')
	gui.sliderdisp(gui.retr('pivlab_axis')) %vectors instead of the residual map
end
acquisition.camera_view_button %CAM button: cameras shown (Image Acquisition, stereo) or camera switch (stereo-PIV)
drawnow;