function blind_time = camera_blind_time(camera_type,camera_sub_type,bitmode)
%Blind time of the camera in µs (end of one exposure -> start of the next one). The oltSync timing
%(PIVlab_calc_oltsync_timings) and the timing graph (initiate_straddling_graph) both read it here. Not in here: the
%exposure times that the camera drivers set (..._synced_start), they are a few µs longer for some cameras.
%These values control the real laser and camera timing. Change them only after a measurement.
%   camera_sub_type   only for OPTRONIS
%   bitmode           acquisition.camera_bits
if isempty(bitmode)
	bitmode = 8;
end
switch camera_type
	case 'OPTOcam' %2/80
		if bitmode == 8
			blind_time = 44;
		else
			blind_time = 96;
		end
	case 'OPTOcam_2_80_v2'
		T = PIVlab_capture_OPTOcam_2_80_v2_timing(bitmode);
		blind_time = T.blind_time;
	case 'OPTOcam_20_9'
		T = PIVlab_capture_OPTOcam_20_9_timing(bitmode,1000,0); %the gap does not depend on pulse distance and energy
		blind_time = T.gap;
	case {'pco_pixelfly','pco_panda','pco_edge26'}
		blind_time = 2;
	case 'chronos'
		blind_time = 8;
	case 'basler'
		blind_time = 130;
	case 'flir'
		blind_time = 425;
	case 'OPTRONIS'
		if isempty(camera_sub_type)
			camera_sub_type = '';
		end
		switch camera_sub_type
			case {'Cyclone-2-2000-M','Cyclone-2-2000-M-bitflow'}
				blind_time = 8;
			case 'Cyclone-1HS-3500-M'
				blind_time = 3;
			case {'Cyclone-25-150-M','Cyclone-25-150-M-bitflow','CyclonePlus-25-M','CyclonePlus-25-M-bitflow'}
				blind_time = 27;
			otherwise %no camera found
				blind_time = 8;
		end
	case 'webcam'
		blind_time = 1000; %no synchronizer, only for the graph
	otherwise
		error('PIVlab:unknownCamera','The blind time of the camera type "%s" is not known (acquisition.camera_blind_time).', camera_type)
end
