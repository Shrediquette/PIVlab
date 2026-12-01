function stereo_Callback(~,~,~)
%"Stereo (2 cameras)": stereo-PIV acquisition with two cameras of the selected type. When it is ticked, PIVlab
%checks that two of them are connected (OPTOcam 2/80: each camera is opened briefly to read its user ID; OPTOcam 20/9:
%by the device name); otherwise the box is unticked again.
handles=gui.gethand;
if get(handles.ac_stereo,'Value') == 1
	camera_type=gui.retr('camera_type');
	if ~acquisition.stereo_supported(camera_type)
		set(handles.ac_stereo,'Value',0);
		gui.custom_msgbox('error',getappdata(0,'hgui'),'Stereo acquisition','Stereo acquisition is not (yet) available for the selected camera.','modal');
	else
		gui.toolsavailable(0,'Looking for the cameras...') %listing the cameras can take more than 10 s
		drawnow
		n_found = connected_cameras(camera_type);
		gui.toolsavailable(1)
		if n_found < 2
			set(handles.ac_stereo,'Value',0);
			msg = ['Stereo acquisition needs two cameras of the selected type. Cameras found: ' ...
				int2str(n_found) '. Please connect both cameras to the computer, and both to the camera output of the synchronizer (Y-cable).'];
			if strcmp(camera_type,'OPTRONIS')
				msg = {msg, PIVlab_capture_OPTRONIS_bitflow_stereo_hint};
			end
			gui.custom_msgbox('error',getappdata(0,'hgui'),'Stereo acquisition',msg,'modal');
		end
	end
end
acquisition.image_amount_Callback %RAM for one or two cameras
stereo.acquisition_stereo_mode %ticked: stereo-PIV mode (lens calibration per camera); unticked: 2D again if nothing is lost
acquisition.camera_view_button %CAM button: cameras shown (only with two cameras)

function n_found = connected_cameras(camera_type)
%number of connected cameras of this type (OPTOcam: by model name, see PIVlab_capture_OPTOcam_model)
n_found = 0;
try
	hwinf = imaqhwinfo;
	for adaptorID = 1:numel(hwinf.InstalledAdaptors)
		info = imaqhwinfo(hwinf.InstalledAdaptors{adaptorID});
		if strcmp(camera_type,'OPTOcam') && (strcmp(info.AdaptorName,'gentl') || strcmp(info.AdaptorName,'mwgentlimaq'))
			n_found = count_OPTOcams(info,'2_80');
		elseif strcmp(camera_type,'OPTRONIS') && strcmp(info.AdaptorName,'bitflow')
			%two Cyclone-2-2000-M on one grabber: both cameras are opened briefly (no message boxes)
			[vids,imaq_error] = PIVlab_capture_OPTRONIS_bitflow_open('PIVMode8bit',2,4,false);
			if imaq_error == 0
				n_found = 2;
			elseif imaq_error == 4 %only camera 1
				n_found = 1;
			end
			for k = 1:numel(vids)
				delete(vids{k});
			end
		elseif strcmp(camera_type,'OPTOcam_20_9') && (strcmp(info.AdaptorName,'gentl') || strcmp(info.AdaptorName,'mwgentlimaq'))
			n_found = count_OPTOcams(info,'20_9');
		elseif strcmp(camera_type,'OPTOcam_2_80_v2') && (strcmp(info.AdaptorName,'gentl') || strcmp(info.AdaptorName,'mwgentlimaq'))
			n_found = count_OPTOcams(info,'2_80_v2'); %no mixed pairs: only two 2/80 v2 count
		end
	end
catch %no Image Acquisition Toolbox
end

function n_found = count_OPTOcams(info,model)
%number of connected OPTOcams of this model (0, 1 or 2); the cameras are opened briefly to read their model name
n_found = 0;
candidates = PIVlab_capture_OPTOcam_candidates(info.DeviceInfo,model); %the most likely cameras first
for c = 1:numel(candidates)
	model_name = PIVlab_capture_OPTOcam_model_name(info.AdaptorName,info.DeviceInfo(candidates(c)).DeviceID);
	if strcmp(PIVlab_capture_OPTOcam_model(model_name),model)
		n_found = n_found+1;
		if n_found == 2
			break %enough for stereo
		end
	end
end
