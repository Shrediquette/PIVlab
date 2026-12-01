function name = PIVlab_capture_OPTOcam_display_name(model)
%PIVlab_capture_OPTOcam_display_name  Name of an OPTOcam model as shown to the user.
%
%   name = PIVlab_capture_OPTOcam_display_name(model)
%
%   model  '20_9', '2_80' or '2_80_v2' (PIVlab_capture_OPTOcam_model)
%   name   'OPTOcam 20/9', 'OPTOcam 2/80' or 'OPTOcam 2/80 v2'
switch model
	case '20_9'
		name = 'OPTOcam 20/9';
	case '2_80'
		name = 'OPTOcam 2/80';
	case '2_80_v2'
		name = 'OPTOcam 2/80 v2';
	otherwise
		name = 'OPTOcam';
end
