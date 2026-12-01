function image_amount_Callback(~,~,~)
camera_type=gui.retr('camera_type');
if strcmp(camera_type,'pco_panda') || strcmp(camera_type,'chronos') || strcmp(camera_type,'pco_pixelfly') || strcmp(camera_type,'pco_edge26')
	%these cameras do not capture into RAM
else
	handles=gui.gethand;
	% assess how many images can be captured to RAM using the image
	% acquisition toolbox (pco doesn't use the toolbox and writes directly
	% to disk
	warning('off','MATLAB:JavaEDTAutoDelegation');
	%free the RAM of previously captured frames to get a good estimate of the free RAM. No imaqreset:
	%that would also close opened cameras and make the next camera start slow.
	vids = imaqfind;
	for k = 1:numel(vids)
		try
			v = vids(k);
			if iscell(v) %imaqfind may return a cell array
				v = v{1};
			end
			flushdata(v);
		catch
		end
	end

	imageamount=str2double(get(handles.ac_imgamount,'String'));
	ac_ROI_general=gui.retr('ac_ROI_general');
	if isempty(ac_ROI_general)
		max_cam_res=gui.retr('max_cam_res');
		ac_ROI_general=[1 1 max_cam_res(1) max_cam_res(2)];
	end
	value=get(handles.ac_config,'value');
	config_string = handles.ac_config.String(value);
	bitmode=8;
	if strcmpi(config_string,'PIVlab LD-PS + Basler acA2000-165um')  %basler cameras
		bitmode=8;
	elseif strcmpi(config_string,'PIVlab LD-PS + FLIR FFY-U3-16S2M')  %flir cameras
		bitmode=8;
	elseif strcmp(camera_type,'OPTOcam')  %OPTOcam 2/80
		bitmode =gui.camera_setting('OPTOcam_bits');
		if isempty (bitmode)
			bitmode=8;
		end
	elseif strcmp(camera_type,'OPTOcam_20_9')  %OPTOcam 20/9
		bitmode =gui.camera_setting('OPTOcam_20_9_bits');
		if isempty (bitmode)
			bitmode=8;
		end
	elseif strcmp(camera_type,'OPTOcam_2_80_v2')  %OPTOcam 2/80 v2
		bitmode =gui.camera_setting('OPTOcam_2_80_v2_bits');
		if isempty (bitmode)
			bitmode=8;
		end
	elseif strcmpi(config_string,'PIVlab LD-PS + OPTRONIS Cyclone')  %OPTRONIS
		bitmode =gui.camera_setting('OPTRONIS_bits');
		if isempty (bitmode)
			bitmode=8;
		end
	end

    grabber_buffers = 0;
    if strcmp(camera_type,'OPTRONIS') && endsWith(gui.retr('camera_sub_type'),'-bitflow')
        grabber_buffers = 0.25; %BitFlow grabber buffers: a quarter of the recorded frames (OPTRONIS bitflow synced_start)
    end
    max_possible_dbl_images = floor(PIVlab_capture_max_possible_images(ac_ROI_general,bitmode,grabber_buffers) / acquisition.capture_cameras); %stereo: both cameras record into RAM
    if imageamount > max_possible_dbl_images
        if get(handles.ac_pivcapture_save,'Value')==1
            if gui.retr('darkmode')
                set(handles.ac_imgamount,'BackgroundColor',[0.75 0 0])
            else
    			set(handles.ac_imgamount,'BackgroundColor',[1 0.5 0])
            end
            if acquisition.capture_cameras > 1
                cameras_text = ' (both cameras record into the RAM)';
            else
                cameras_text = '';
            end
            gui.custom_msgbox('warn',getappdata(0,'hgui'),'Not enough RAM', ...
                [int2str(imageamount) ' double images do not fit into the free RAM' cameras_text '.' newline newline ...
                'Recommended maximum with the current image size and bit depth: ' int2str(max_possible_dbl_images) ' double images.'],'modal');
        end
    else
        if gui.retr('darkmode')
            set(handles.ac_imgamount,'BackgroundColor',[35/255 35/255 35/255])
        else
    		set(handles.ac_imgamount,'BackgroundColor',[1 1 1])
        end
    end
end

