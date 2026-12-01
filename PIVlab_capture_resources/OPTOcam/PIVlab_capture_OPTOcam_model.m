function model = PIVlab_capture_OPTOcam_model(model_name)
%PIVlab_capture_OPTOcam_model  Which OPTOcam a camera is, from its model name.
%
%   model = PIVlab_capture_OPTOcam_model(model_name)
%
%   model_name  DeviceModelName of the camera (PIVlab_capture_OPTOcam_model_name opens the camera to read it)
%   model       '20_9' (OPTOcam 20/9), '2_80_v2' (OPTOcam 2/80 v2), '2_80' (OPTOcam 2/80) or '' (another camera)
%
%   It is the only place where the models are told apart. The two Balluff cameras (20/9 and 2/80 v2) have the
%   same vendor and product ID, so their device names in imaqhwinfo only differ in the serial number.
%   OPTOcam 2/80: the whole model name has to match the pattern (the color version ends in 'c').

model = '';
if ~(ischar(model_name) || isstring(model_name))
	return
end
model_name = strtrim(char(model_name));
if strcmp(model_name,'BF3-5M-0204AG')
	model = '20_9';
elseif strcmp(model_name,'BF3-5M-0024BG')
	model = '2_80_v2';
elseif ~isempty(regexp(model_name,'^.{5}20-16.{2}m$','once'))
	model = '2_80';
end
