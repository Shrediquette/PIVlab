function bitmode = camera_bits(camera_type)
%Bit depth (8 or 12) set for the camera: every OPTOcam model has its own setting, all other cameras use
%'OPTOcam_bits' (as before). 8 when nothing is set.
switch camera_type
	case 'OPTOcam_20_9'
		bitmode = gui.camera_setting('OPTOcam_20_9_bits');
	case 'OPTOcam_2_80_v2'
		bitmode = gui.camera_setting('OPTOcam_2_80_v2_bits');
	otherwise
		bitmode = gui.camera_setting('OPTOcam_bits');
end
if isempty(bitmode)
	bitmode = 8;
end
