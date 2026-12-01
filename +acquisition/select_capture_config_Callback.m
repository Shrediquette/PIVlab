function select_capture_config_Callback (src,~,~)
handles=gui.gethand;
value=get(handles.ac_config,'value');
config_string = char(handles.ac_config.String(value));

%"PIVlab LD-PS + OPTOcam": the connected model (2/80, 2/80 v2 or 20/9) is detected here. The rest of PIVlab only
%sees camera_type ('OPTOcam' = 2/80, 'OPTOcam_2_80_v2' = 2/80 v2, 'OPTOcam_20_9' = 20/9). With no OPTOcam, the 2/80 settings are used for the
%laser and 'OPTOcam_missing' is true (capture, live image, ROI and camera settings refuse to start).
%The model is detected once per session (opening the cameras takes seconds). It is detected again when the
%user selects the entry in the menu, and after a failed start (PIVlab_capture_OPTOcam_model_changed).
OPTOcam_model = '';
if strcmpi(config_string,'PIVlab LD-PS + OPTOcam')
	selected_in_menu = nargin > 0 && isequal(src,handles.ac_config);
	OPTOcam_model = detect_OPTOcam_model(selected_in_menu);
end
config_key = [config_string ' ' OPTOcam_model]; %another detected OPTOcam model counts as another configuration

old_setting=gui.retr('old_setting');
if ~ischar(old_setting)
	old_setting='';
end
gui.put ('old_setting',config_key)
if ~strcmpi(config_key,old_setting) && isempty(OPTOcam_model) %different camera/laser combination selected (the OPTOcam detection has released the cameras already)
	gui.toolsavailable(0,'Releasing the previous camera...') %the first imaq call can take seconds
	drawnow
	try
		delete(imaqfind); imaqreset %release the previous camera (some drivers keep it open between starts), re-enumerate
	catch %no Image Acquisition Toolbox
	end
	gui.toolsavailable(1)
end
old_setting = strtrim(old_setting); %the comparisons below compare the menu text (+ model for the OPTOcam)
config_string = strtrim(config_key);
%No OPTOcam found: the laser still works (with the 2/80 timing); only the camera functions refuse to start
OPTOcam_missing = strcmpi(config_string,'PIVlab LD-PS + OPTOcam none');
gui.put('OPTOcam_missing',OPTOcam_missing); %read by PIVlab_capture_OPTOcam_missing
if OPTOcam_missing
	config_string = 'PIVlab LD-PS + OPTOcam 2_80';
end

gui.put('do_realtime',0);
set(handles.ac_realtime,'Value',0)
if strcmpi(config_string,'Nd:YAG (SimpleSync) + pco.pixelfly usb') || strcmpi(config_string,'Nd:YAG (SimpleSync) + pco.panda 26 DS')
	set(handles.ac_enable_ext_trigger , 'Visible', 'on')
else
	set(handles.ac_enable_ext_trigger , 'Visible', 'off')
	set(handles.ac_enable_ext_trigger , 'value', 0)
end

if strcmpi(config_string,'Nd:YAG (SimpleSync) + pco.pixelfly usb') || strcmpi(config_string,'PIVlab LD-PS + pco.pixelfly usb') % ILA.piv nano / pco pixelfly with evergreen or LD-PS
	gui.put('camera_type','pco_pixelfly'); % Exposure start -> Q1 delay
	gui.put('f1exp',406); % Exposure start -> Q1 delay
	gui.put('f1exp_cam',400); %exposure time setting first frame
	gui.put('master_freq',15);
	gui.put('binning',1);
	avail_freqs={'5' '3' '1.5' '1'};
	gui.put('max_cam_res',[1392,1040]);
	gui.put('min_allowed_interframe',10);
	gui.put('blind_time',1);
	set(handles.ac_fps,'string',avail_freqs);
	%if get(handles.ac_fps,'value') > numel(avail_freqs)
	if ~strcmpi(config_string,old_setting)
		set(handles.ac_fps,'value',numel(avail_freqs))
	end
	%end
end
if strcmpi(config_string,'Nd:YAG (SimpleSync) + pco.panda 26 DS') || strcmpi(config_string,'PIVlab LD-PS + pco.panda 26 DS')% pco panda with evergreen or LD-PS
	gui.put('camera_type','pco_panda');
	gui.put('f1exp',352) % Exposure start -> Q1 delay
	%disp('testing laserdiode')
	%put('f1exp_cam',300)
	%put('master_freq',3);
	gui.put('f1exp_cam',350); %exposure time setting first frame
	if strcmpi(config_string,'Nd:YAG (SimpleSync) + pco.panda 26 DS') % Nd:YAG laser with panda : limited to 15 Hz
		gui.put('master_freq',15); %master frequency driving the Nd:YAG laser
		avail_freqs={'15' '7.5' '5' '3' '1.5' '1'};
	end
	if strcmpi(config_string,'PIVlab LD-PS + pco.panda 26 DS') %LD-PS laser with panda : limited to 50 Hz
		gui.put('master_freq',45); %was 50, but gives inaccurate capture frequencies at lower numbers.
		avail_freqs={'45' '22.5' '15' '7.5' '5' '3' '1.5' '1'};
	end

	gui.put('max_cam_res',[5120,5120]);
	gui.put('min_allowed_interframe',10);
	gui.put('blind_time',1);
	set(handles.ac_fps,'string',avail_freqs);
	%if get(handles.ac_fps,'value') > numel(avail_freqs)
	if ~strcmpi(config_string,old_setting)
		set(handles.ac_fps,'value',numel(avail_freqs))
	end
	%end
end
if strcmpi(config_string,'PIVlab LD-PS + pco.edge 26 DS CLHS')% pco edge 26ds clhs with LD-PS
	gui.put('camera_type','pco_edge26');
	gui.put('f1exp',352) % Exposure start -> Q1 delay
	gui.put('f1exp_cam',350); %exposure time setting first frame
	gui.put('master_freq',45); %
	%disp('I think these are not used in new synchronizer... Are they?')
	avail_freqs={'750' '300' '180' '100' '70' '25'};
	gui.put('max_cam_res',[5120,5120]);
	gui.put('min_allowed_interframe',5);
	gui.put('blind_time',1);
	set(handles.ac_fps,'string',avail_freqs);
	%if get(handles.ac_fps,'value') > numel(avail_freqs)
	if ~strcmpi(config_string,old_setting)
		set(handles.ac_fps,'value',numel(avail_freqs))
	end
	%end
end
if strcmpi(config_string,'PIVlab LD-PS + Chronos') % chronos LD-PS
	gui.put('camera_type','chronos');
	gui.put('f1exp',352) % Exposure start -> Q1 delay
	%disp('testing laserdiode')
	%put('f1exp_cam',300)
	%put('master_freq',3);
	gui.put('f1exp_cam',350); %exposure time setting first frame
	gui.put('master_freq',15);
	avail_freqs={'850' '600' '500' '400' '300' '200' '150' '100' '70' '50' '25' '10'};
	gui.put('max_cam_res',[1280,1024]);
	gui.put('min_allowed_interframe',20);
	gui.put('blind_time',6);
	set(handles.ac_fps,'string',avail_freqs);
	%if get(handles.ac_fps,'value') > numel(avail_freqs)
	if ~strcmpi(config_string,old_setting)
		set(handles.ac_fps,'value',numel(avail_freqs))
	end
	%end
end
if strcmpi(config_string,'PIVlab LD-PS + Basler acA2000-165um') % basler
	gui.put('camera_type','basler');
	gui.put('f1exp',352) % Exposure start -> Q1 delay
	%disp('testing laserdiode')
	%put('f1exp_cam',300)
	%put('master_freq',3);
	gui.put('f1exp_cam',350); %exposure time setting first frame
	gui.put('master_freq',15);
	avail_freqs={'168' '100' '75' '60' '50' '25' '10'};
	gui.put('max_cam_res',[2048,1088]);
	gui.put('min_allowed_interframe',150);
	gui.put('blind_time',130);
	set(handles.ac_fps,'string',avail_freqs);
	%if get(handles.ac_fps,'value') > numel(avail_freqs)
	if ~strcmpi(config_string,old_setting)
		set(handles.ac_fps,'value',numel(avail_freqs))
	end
	%end
end
if strcmpi(config_string,'PIVlab LD-PS + FLIR FFY-U3-16S2M') % Flir
	gui.put('camera_type','flir');
	gui.put('f1exp',352) % Exposure start -> Q1 delay
	%disp('testing laserdiode')
	%put('f1exp_cam',300)
	%put('master_freq',3);
	gui.put('f1exp_cam',350); %exposure time setting first frame
	gui.put('master_freq',15);
	avail_freqs={'60' '50' '40' '30' '20' '10'};
	gui.put('max_cam_res',[1440,1080]);
	gui.put('min_allowed_interframe',470);
	gui.put('blind_time',425);
	set(handles.ac_fps,'string',avail_freqs);
	%if get(handles.ac_fps,'value') > numel(avail_freqs)
	if ~strcmpi(config_string,old_setting)
		set(handles.ac_fps,'value',numel(avail_freqs))
	end
	%end
end
if strcmpi(config_string,'PIVlab LD-PS + OPTOcam 2_80') % OPTOcam 2/80 (detected)
	gui.put('camera_type','OPTOcam');
	gui.put('f1exp',352) % Exposure start -> Q1 delay
	gui.put('f1exp_cam',350); %exposure time setting first frame
	gui.put('master_freq',15);
	avail_freqs={'160' '100' '80' '60' '50' '25' '5'}; %low fps removed, camera might skip frames. 320 and 400 fps removed: frames get lost at the start of the recording.
	gui.put('max_cam_res',[1936,1216]);
	%default min_interframe is for 8 bits.
	OPTOcam_bits =gui.camera_setting('OPTOcam_bits');
	if isempty (OPTOcam_bits)
		OPTOcam_bits=8;
		gui.set_camera_setting('OPTOcam_bits',8); %8bit
	end

	if OPTOcam_bits==8
		gui.put('min_allowed_interframe',62); %8bit
		gui.put('blind_time',44);
	elseif OPTOcam_bits==12
		gui.put('min_allowed_interframe',128); %12bit
		gui.put('blind_time',96);
	end
	set(handles.ac_fps,'string',avail_freqs);
	%if get(handles.ac_fps,'value') > numel(avail_freqs)
	if ~strcmpi(config_string,old_setting)
		set(handles.ac_fps,'value',numel(avail_freqs))
	end
	%end
end
if strcmpi(config_string,'PIVlab LD-PS + OPTOcam 20_9') % OPTOcam 20/9 (detected, double-frame PIV camera)
	gui.put('camera_type','OPTOcam_20_9');
	gui.put('f1exp',352) % Exposure start -> Q1 delay (placeholder; refine with Line0/Line4 measurement)
	gui.put('f1exp_cam',350); %exposure time setting first frame (placeholder)
	gui.put('master_freq',15);
	%double-image (image-pair) rates. These match the ROI presets (see calibROI_Callback / setdefaultroi):
	%608²:68/57  1024²:43/36  1504²:30/25  2256²:21/17  4512²:9/5 (8bit/12bit), plus slower rates.
	avail_freqs={'68' '57' '43' '36' '30' '25' '21' '17' '9' '5' '3' '1'};
	gui.put('max_cam_res',[4512,4512]);
	OPTOcam_20_9_bits =gui.camera_setting('OPTOcam_20_9_bits');
	if isempty (OPTOcam_20_9_bits)
		OPTOcam_20_9_bits=8;
		gui.set_camera_setting('OPTOcam_20_9_bits',8); %8 bit by default (highest pair rate)
	end
	%Timing limits from the shared double-frame model (constants measured on Line0/Line4).
	%The absolute floor is the trigger delay jitter + the frame gap; the real minimum also
	%depends on the laser pulse length and is checked again in piv_capture_Callback.
	T209 = PIVlab_capture_OPTOcam_20_9_timing(OPTOcam_20_9_bits,1000,0);
	gui.put('blind_time',T209.gap);
	%GUI limit: a "clean" number (15 us in 8 bit, 20 us in 12 bit) above the physical floor; the timing model is unchanged.
	%The same three values are refreshed by PIVlab_capture_OPTOcam_20_9_settings_GUI when the bit depth changes.
	gui.put('min_allowed_interframe',max(T209.min_interframe_gui,ceil(T209.min_off_time)));
	gui.put('max_allowed_interframe',floor(T209.max_interframe));
	set(handles.ac_fps,'string',avail_freqs);
	if ~strcmpi(config_string,old_setting)
		set(handles.ac_fps,'value',numel(avail_freqs))
		gui.put('binning',1); %do not inherit a binning that was set for another camera
	end
end
if strcmpi(config_string,'PIVlab LD-PS + OPTOcam 2_80_v2') % OPTOcam 2/80 v2 (detected; one frame per trigger like the 2/80)
	gui.put('camera_type','OPTOcam_2_80_v2');
	gui.put('f1exp',352) % Exposure start -> Q1 delay (as for the 2/80)
	gui.put('f1exp_cam',350); %exposure time setting first frame (as for the 2/80)
	gui.put('master_freq',15);
	avail_freqs={'160' '100' '80' '60' '50' '25' '5'}; %as for the 2/80
	gui.put('max_cam_res',[1936,1216]);
	OPTOcam_2_80_v2_bits =gui.camera_setting('OPTOcam_2_80_v2_bits');
	if isempty (OPTOcam_2_80_v2_bits)
		OPTOcam_2_80_v2_bits=8;
		gui.set_camera_setting('OPTOcam_2_80_v2_bits',8); %8 bit by default (highest frame rate)
	end
	%the same values are refreshed by PIVlab_capture_OPTOcam_2_80_v2_settings_GUI when the bit depth changes
	T = PIVlab_capture_OPTOcam_2_80_v2_timing(OPTOcam_2_80_v2_bits);
	gui.put('min_allowed_interframe',T.min_allowed_interframe);
	gui.put('blind_time',T.blind_time);
	set(handles.ac_fps,'string',avail_freqs);
	if ~strcmpi(config_string,old_setting)
		set(handles.ac_fps,'value',numel(avail_freqs))
		gui.put('binning',1); %do not inherit a binning that was set for another camera
	end
end
if strcmpi(config_string,'PIVlab LD-PS + OPTRONIS Cyclone') % OPTRONIS
	gui.put('camera_type','OPTRONIS');
	camera_sub_type=gui.retr('camera_sub_type');
	if isempty (camera_sub_type) %this means that hotplugging camera type will not be possible: Camera type will only be detected at first start of PIVlab.
		try
			gui.toolsavailable(0,'Detecting OPTRONIS camera type...')
			[~,camera_sub_type] = PIVlab_capture_OPTRONIS_unified_cam_detect();
			gui.put('camera_sub_type',camera_sub_type);
			gui.busy_hint(['Detected: ' camera_sub_type]);drawnow
		catch ME
			gui.toolsavailable(1)
			camera_sub_type=' ';
		end
		gui.toolsavailable(1)
	end
	gui.put('f1exp',352) % Exposure start -> Q1 delay
	gui.put('f1exp_cam',350); %exposure time setting first frame
	gui.put('master_freq',15);

	switch camera_sub_type
		case 'Cyclone-2-2000-M'
			if ~verLessThan('matlab','25')
				avail_freqs={'10000' '5000' '2000' '1750' '1500' '1000' '500' '250' '100' '50'};
			else
				avail_freqs={'2000' '1750' '1500' '1000' '500' '250' '100' '50'};
			end
			gui.put('max_cam_res',[1920,1080]);
			gui.put('min_allowed_interframe',20);
			gui.put('blind_time',3);
		case 'Cyclone-1HS-3500-M'
			if ~verLessThan('matlab','25')
				avail_freqs={'12200' '9200' '3500' '2000' '1750' '1500' '1000' '500' '250' '100' '50'};
			else
				avail_freqs={'3500' '2000' '1750' '1500' '1000' '500' '250' '100' '50'};
			end
			gui.put('max_cam_res',[1280,860]);
			gui.put('min_allowed_interframe',20);
			gui.put('blind_time',3);
		case 'Cyclone-25-150-M'
			if ~verLessThan('matlab','25')
				avail_freqs={'1000' '650' '300' '145' '100' '75' '50' '20'};
			else
				avail_freqs={'145' '100' '75' '50' '20'};
			end
			gui.put('max_cam_res',[5120,5120]);
			gui.put('min_allowed_interframe',40);
			gui.put('blind_time',25);
		case 'CyclonePlus-25-M'
			avail_freqs={'1000' '650' '300' '145' '100' '75' '50' '20'};
			gui.put('max_cam_res',[5120,5120]);
			gui.put('min_allowed_interframe',40);
			gui.put('blind_time',25);
		case 'Cyclone-2-2000-M-bitflow'
			avail_freqs={'10000' '5000' '2000' '1750' '1500' '1000' '500' '250' '100' '50'};
			gui.put('max_cam_res',[1920,1080]);
			gui.put('min_allowed_interframe',20);
			gui.put('blind_time',3);
		case 'Cyclone-25-150-M-bitflow'
			avail_freqs={'1000' '650' '300' '145' '100' '75' '50' '20'};
			gui.put('max_cam_res',[5120,5120]);
			gui.put('min_allowed_interframe',40);
			gui.put('blind_time',25);
		case 'CyclonePlus-25-M-bitflow'
			avail_freqs={'1000' '650' '300' '145' '100' '75' '50' '20'};
			gui.put('max_cam_res',[5120,5120]);
			gui.put('min_allowed_interframe',40);
			gui.put('blind_time',25);
		otherwise
			gui.custom_msgbox('error',getappdata(0,'hgui'),'No camera found',{'No camera found. Is it connected and powered on?' 'Is the ''Image Acquisition Toolbox Support Package for GenICam Interface'' or the BitFlow MATLAB IMAQ Adaptor installed?'},'modal');
			disp('Camera detection unsuccesful.')
			avail_freqs={'2000' '1750' '1500' '1000' '500' '250' '100' '50'};
			gui.put('max_cam_res',[1920,1080]);
			gui.put('min_allowed_interframe',20);
			gui.put('blind_time',3);
	end
	if str2double(get(handles.ac_expo,'string')) > 49
		set(handles.ac_expo,'string','49'); %at least the cyclone 2-2000-m has a max exposure time of 49.99 ms. So default 50 ms will result in error message.
	end
	set(handles.ac_fps,'string',avail_freqs);
	%if get(handles.ac_fps,'value') > numel(avail_freqs)
	if ~strcmpi(config_string,old_setting)
		set(handles.ac_fps,'value',numel(avail_freqs))
	end
	%end
end
if strcmpi(config_string,'Webcam demo (no synchronizer)')
	webcam_err=0;
	try
		camlist=webcamlist;
        disp(camlist{:})
    catch ME
		webcam_err=1;
        camlist=[];
        disp(ME.message)
        %matlabpath
	end
	if isempty(camlist)
		webcam_err=1;
	end
	if webcam_err~=1
		gui.put('camera_type','webcam');
		gui.put('f1exp',352) %random numbers
		gui.put('f1exp_cam',350); %random numbers
		gui.put('master_freq',15); %random numbers
		avail_freqs={'25'}; %random numbers
		gui.put('max_cam_res',[640,480]); %random numbers
		gui.put('min_allowed_interframe',1000); %random numbers
		gui.put('blind_time',1000); %random numbers
		set(handles.ac_fps,'string',avail_freqs);
		%if get(handles.ac_fps,'value') > numel(avail_freqs)
		if ~strcmpi(config_string,old_setting)
			set(handles.ac_fps,'value',numel(avail_freqs))
        end
    else
        if ~verLessThan('matlab','25')
            message='Tried to access the webcam for demoing PIVlab''s PIV capture features. But the webcam could not be accessed. This function requires a webcam and the MATLAB Support Package for USB Webcams add-on. It is free and can be downloaded <a href="https://www.mathworks.com/matlabcentral/fileexchange/45182-matlab-support-package-for-usb-webcams">here</a>.';
            uialert(getappdata(0,'hgui'),message,'No webcam','icon','warning','Interpreter','html');
        else
            disp('https://www.mathworks.com/matlabcentral/fileexchange/45182-matlab-support-package-for-usb-webcams')
            gui.custom_msgbox('error',getappdata(0,'hgui'),'No webcam','Could not access webcam. This function requires the free MATLAB Support Package for USB Webcams add-on (the link is now displayed in the command window).','modal');
        end
        set(handles.ac_config,'value',2); %webcam unavailable: fall back to the first real camera (index 2, OPTOcam), off the failed webcam entry (index 1)
		acquisition.select_capture_config_Callback
        return
    end
    %disable controls for syncrhonizer
    handles.ac_fps.Enable = 'off';
    handles.ac_interpuls.Enable = 'off';
	handles.ac_power.Enable = 'off';
	handles.ac_enable_straddling_figure.Enable = 'off';
	handles.ac_low_energy_mode.Enable = 'off';
	handles.ac_lasertoggle.Enable = 'off';
	handles.ac_enable_ext_trigger.Enable = 'off';
	handles.ac_calibBinning.Enable = 'off';
	handles.ac_calibROI.Enable = 'off';
	handles.ac_lensctrl.Enable = 'off';
	handles.ac_camera_setup.Enable = 'off';
	handles.ac_expo.Enable = 'off';
	%handles.uipanelac_capture.Enable = 'off';
	handles.ac_connect.Enable = 'off';
	handles.ac_comport.Enable = 'off';

else % not the webcam --> enable all controls
	%disable controls for syncrhonizer
	handles.ac_fps.Enable = 'on';
	handles.ac_interpuls.Enable = 'on';
	handles.ac_power.Enable = 'on';
	handles.ac_enable_straddling_figure.Enable = 'on';
	handles.ac_low_energy_mode.Enable = 'on';
	handles.ac_lasertoggle.Enable = 'on';
	handles.ac_enable_ext_trigger.Enable = 'on';
	handles.ac_calibBinning.Enable = 'on';
	handles.ac_calibROI.Enable = 'on';
	handles.ac_lensctrl.Enable = 'on';
	handles.ac_camera_setup.Enable = 'on';
	handles.ac_expo.Enable = 'on';
	%handles.uipanelac_capture.Enable = 'on';
	handles.ac_connect.Enable = 'on';
	handles.ac_comport.Enable = 'on';
end
%"Stereo (2 cameras)" only for cameras that support stereo acquisition
if acquisition.stereo_supported(gui.retr('camera_type')) && ~OPTOcam_missing
	handles.ac_stereo.Enable = 'on';
else
	handles.ac_stereo.Value = 0;
	handles.ac_stereo.Enable = 'off';
end
gui.apply_pending_popup(handles.ac_fps) %frame rate of the last session / loaded settings, if this camera has it
acquisition.exposure_Callback
straddling_figure=findobj('tag','straddling_figure');
acquisition.initiate_straddling_graph
acquisition.camera_view_button %CAM button: stereo may have been switched off

function model = detect_OPTOcam_model(selected_in_menu)
%'2_80', '2_80_v2', '20_9' or 'none'. A model found before in this session is used again, unless the user selected the
%entry in the menu. A list found just before (PIVlab_capture_OPTOcam_model_changed) is used once instead of
%enumerating the cameras again. 'none' is not kept: a camera that is connected later is found next time.
model = gui.retr('OPTOcam_session_model');
models = gui.retr('OPTOcam_detected_models');
gui.put('OPTOcam_detected_models',[]);
if ischar(model) && ~selected_in_menu && ~iscell(models)
	return %found before in this session
end
gui.put('OPTOcam_session_model',[]);
if ~iscell(models)
	gui.toolsavailable(0,'Looking for the OPTOcam...') %releasing the cameras and opening them takes seconds
	drawnow
	[models,imaq_error] = PIVlab_capture_OPTOcam_detect();
	gui.toolsavailable(1)
else
	imaq_error = 0;
end
if imaq_error == 1
	model = 'none';
	gui.custom_msgbox('error',getappdata(0,'hgui'),'Error','Error: Image Acquisition Toolbox not available! The OPTOcam needs the Image Acquisition Toolbox.','modal');
elseif imaq_error == 2
	model = 'none';
	disp('https://de.mathworks.com/matlabcentral/fileexchange/45180')
	gui.custom_msgbox('error',getappdata(0,'hgui'),'Error, support package missing',{'ERROR: gentl adaptor not found. Please got to Matlab file exchange and search for "GenICam Interface " to install it.' 'Link: https://de.mathworks.com/matlabcentral/fileexchange/45180'},'modal');
elseif isempty(models)
	model = 'none';
	gui.custom_msgbox('error',getappdata(0,'hgui'),'No OPTOcam found','No OPTOcam found. Connect it and select the entry again.','modal');
elseif isscalar(models)
	model = models{1};
else %several OPTOcam models are connected
	names = cell(1,numel(models));
	for k = 1:numel(models)
		names{k} = PIVlab_capture_OPTOcam_display_name(models{k});
	end
	answer = gui.custom_msgbox('quest',getappdata(0,'hgui'),'Several OPTOcam models connected', ...
		['These OPTOcam models are connected: ' strjoin(names,', ') '. Which one should be used?'],'modal',names,names{1});
	model = models{1};
	for k = 1:numel(models)
		if strcmp(answer,names{k})
			model = models{k};
		end
	end
end
if ~strcmp(model,'none')
	disp(['Detected camera: ' PIVlab_capture_OPTOcam_display_name(model)])
	gui.put('OPTOcam_session_model',model); %used again until the user selects the entry again
end
