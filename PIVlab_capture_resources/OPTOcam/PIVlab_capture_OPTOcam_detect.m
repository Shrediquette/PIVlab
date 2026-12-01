function [models,imaq_error] = PIVlab_capture_OPTOcam_detect()
%PIVlab_capture_OPTOcam_detect  Which OPTOcam models are connected.
%
%   [models,imaq_error] = PIVlab_capture_OPTOcam_detect()
%
%   models      cell array with the connected models, each once, sorted: e.g. {}, {'2_80'}, {'20_9','2_80_v2'}
%               (two OPTOcam 2/80 of a stereo setup give {'2_80'})
%   imaq_error  0 = ok, 1 = no Image Acquisition Toolbox, 2 = no GenTL adaptor
%
%   All opened videoinputs are released and the toolbox is reset first, otherwise a camera that was plugged
%   in after the last reset is not listed. Every GenTL camera is opened briefly (1 to 3 s each) to read its
%   model name (PIVlab_capture_OPTOcam_model). The GUI does this once per session
%   (select_capture_config_Callback).

models = {};
imaq_error = 0;
try
	delete(imaqfind);
	imaqreset
	warning('off','imaq:gentl:noSupportedPixelFormat')
	hwinf = imaqhwinfo;
catch
	imaq_error = 1;
	return
end
imaq_error = 2;
for adaptorID = 1:numel(hwinf.InstalledAdaptors)
	%'gentl' in a normal MATLAB, 'mwgentlimaq' when the adaptor was registered by path (imaqregister)
	if ~any(strcmp(hwinf.InstalledAdaptors{adaptorID},{'gentl','mwgentlimaq'}))
		continue
	end
	imaq_error = 0;
	try
		info = imaqhwinfo(hwinf.InstalledAdaptors{adaptorID});
		for CamID = 1:numel(info.DeviceInfo)
			model_name = PIVlab_capture_OPTOcam_model_name(info.AdaptorName,info.DeviceInfo(CamID).DeviceID);
			model = PIVlab_capture_OPTOcam_model(model_name);
			if ~isempty(model) && ~any(strcmp(models,model))
				models{end+1} = model; %#ok<AGROW>
			end
		end
	catch
	end
end
models = sort(models); %fixed order: '20_9', '2_80', '2_80_v2'
