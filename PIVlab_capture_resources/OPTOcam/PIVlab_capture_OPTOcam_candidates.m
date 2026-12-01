function candidates = PIVlab_capture_OPTOcam_candidates(device_info,model)
%PIVlab_capture_OPTOcam_candidates  GenTL devices in the order in which to look for an OPTOcam model.
%
%   candidates = PIVlab_capture_OPTOcam_candidates(device_info,model)
%
%   device_info  imaqhwinfo(adaptor).DeviceInfo
%   model        the model that is looked for: '20_9', '2_80_v2' or '2_80'
%   candidates   indices into device_info, all devices, the most likely first
%
%   The model is only known after opening the camera (PIVlab_capture_OPTOcam_model_name), so the most likely
%   cameras are opened first. Only the order depends on the device name, no camera is left out:
%   the Balluff cameras (20/9, 2/80 v2) have the USB vendor ID 'VID164C' in their device name.

balluff = [];
others = [];
for CamID = 1:numel(device_info)
	if contains(char(device_info(CamID).DeviceName),'VID164C','IgnoreCase',true)
		balluff(end+1) = CamID; %#ok<AGROW>
	else
		others(end+1) = CamID; %#ok<AGROW>
	end
end
if strcmp(model,'2_80')
	candidates = [others balluff];
else
	candidates = [balluff others];
end
