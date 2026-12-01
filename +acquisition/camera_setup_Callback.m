function camera_setup_Callback(~,~,~)
if PIVlab_capture_OPTOcam_missing %"OPTOcam" selected, but none was found
	return
end
camera_type=gui.retr('camera_type');
if strcmp(camera_type,'chronos')
    PIVlab_capture_chronos_settings_GUI
elseif strcmp(camera_type,'OPTOcam')
    PIVlab_capture_OPTOcam_settings_GUI
elseif strcmp(camera_type,'OPTOcam_20_9')
    PIVlab_capture_OPTOcam_20_9_settings_GUI
elseif strcmp(camera_type,'OPTOcam_2_80_v2')
    PIVlab_capture_OPTOcam_2_80_v2_settings_GUI
elseif strcmp(camera_type,'OPTRONIS')
    camera_sub_type=gui.retr('camera_sub_type');
    if endsWith(camera_sub_type, '-bitflow')
        PIVlab_capture_OPTRONIS_bitflow_settings_GUI
    elseif ~verLessThan('matlab','25')
        PIVlab_capture_OPTRONIS_settings_GUI
    else
        gui.custom_msgbox('warn',getappdata(0,'hgui'),'Newer Matlab required','OPTRONIS cameras require at least Matlab R2025a to set bit depth and gain.','modal');
    end
elseif strcmp(camera_type,'pco_panda') || strcmp(camera_type,'pco_edge26')
    PIVlab_capture_panda_settings_GUI
else
    gui.custom_msgbox('error',getappdata(0,'hgui'),'Not available','Not available for the selected camera model.','modal');
end