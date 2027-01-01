function bitmode = camera_bits(camera_type)
%Bit depth of the camera: every camera type has its own setting. Used for the acquisition log, the timing of
%the oltSync and the needed memory. A new camera type needs its own case here.
switch camera_type
	case 'OPTOcam'
		bitmode = gui.camera_setting('OPTOcam_bits');
	case 'OPTOcam_20_9'
		bitmode = gui.camera_setting('OPTOcam_20_9_bits');
	case 'OPTOcam_2_80_v2'
		bitmode = gui.camera_setting('OPTOcam_2_80_v2_bits');
	case 'OPTRONIS'
		bitmode = gui.camera_setting('OPTRONIS_bits');
	case 'chronos'
		bitmode = gui.camera_setting('Chronos_bits');
		if isempty(bitmode)
			bitmode = 12; %default of the Chronos setup window
		end
	case {'pco_pixelfly','pco_panda','pco_edge26'}
		bitmode = 16; %no setting, the files have 16 bit
	case {'basler','flir','webcam'}
		bitmode = 8; %no setting
	otherwise
		error('PIVlab:unknownCamera','The bit depth of the camera type "%s" is not known (acquisition.camera_bits).', camera_type)
end
if isempty(bitmode) %nothing set yet
	bitmode = 8;
end
