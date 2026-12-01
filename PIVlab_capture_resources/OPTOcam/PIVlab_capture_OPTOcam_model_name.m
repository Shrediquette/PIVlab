function model_name = PIVlab_capture_OPTOcam_model_name(adaptor,device_id)
%PIVlab_capture_OPTOcam_model_name  DeviceModelName of a GenTL camera ('' if it cannot be read).
%
%   model_name = PIVlab_capture_OPTOcam_model_name(adaptor,device_id)
%
%   adaptor    'gentl' or 'mwgentlimaq'
%   device_id  DeviceID of one entry of imaqhwinfo(adaptor).DeviceInfo
%
%   If the camera is already open in PIVlab, the model name is read from that videoinput. Otherwise the camera
%   is opened briefly (1 to 3 s) and closed again.

model_name = '';
try
	opened = imaqfind('DeviceID',device_id);
	if iscell(opened) %imaqfind returns a cell array here
		opened = [opened{:}];
	end
	for k = 1:numel(opened)
		if isvalid(opened(k)) && contains(opened(k).Name,['-' adaptor '-']) %Name: format-adaptor-DeviceID
			OPTOcam_src = opened(k).Source; %imaq: vid.Source.DeviceModelName in one expression is not allowed
			model_name = char(OPTOcam_src.DeviceModelName);
			return
		end
	end
	vid = videoinput(adaptor,device_id);
	try
		OPTOcam_src = vid.Source;
		model_name = char(OPTOcam_src.DeviceModelName);
	catch
	end
	delete(vid);
catch
end
