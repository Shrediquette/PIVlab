function piv_capture_Callback(~,~,~)
gui.put('capturing',0);
if PIVlab_capture_OPTOcam_missing %"OPTOcam" selected, but none was found
	return
end
camera_type=gui.retr('camera_type');
handles=gui.gethand;
hgui=getappdata(0,'hgui');
value=get(handles.ac_config,'value');
config_string = handles.ac_config.String(value);
try
	if ~strcmpi(config_string,'Webcam demo (no synchronizer)')
		acquisition.control_simple_sync_serial(0,0);
	end
catch
	%keyboard
end
%% pco.edge only: display a warning if user selected to stream data to the disk
% this might skip frames. User should always capture to RAM; then save to disk
if strcmp(camera_type,'pco_edge26')
	if get(handles.ac_pivcapture_save,'Value')==1
		panda_filetype=gui.camera_setting('panda_filetype');
		if isempty (panda_filetype)
			panda_filetype='Single TIFF';
		end
		if ~strcmpi(panda_filetype,'Computer RAM -> single TIFF files')
			ramsave = gui.custom_msgbox('quest',getappdata(0,'hgui'),'Warning',['The data of the pco.edge 26 DS CLHS should be captured to RAM, otherwise frames might be skipped.' newline newline 'How should I proceed with the capture?'],'modal',{'Enable RAM capture','Stream to disk', 'Cancel'},'Stream to disk');
			if strmatch(ramsave,'Cancel')==1
				return
			elseif strmatch(ramsave,'Enable RAM capture')==1
				gui.set_camera_setting('panda_filetype','Computer RAM -> single TIFF files');
				% capture can continue normally
			elseif strmatch(ramsave,'Stream to disk')==1
				%dont change anything
				% capture can continue normally
			end
		end
	end
end

required_files_check=1;
if strcmp(camera_type,'pco_pixelfly') || strcmp(camera_type,'pco_panda') || strcmp(camera_type,'pco_edge26') %calib
	if exist('pco_camera_load_defines.m','file') && exist('pco_recorder.dll','file') %pco.matlab must be installed and permanently added to the search path
		required_files_check=1;
	else
		required_files_check=0;
	end
end
if required_files_check
	button = gui.custom_msgbox('quest',getappdata(0,'hgui'),'Warning','Arm Laser and camera?','modal',{'Yes','Cancel'},'Yes');
	if strmatch(button,'Yes')==1
		gui.put('cancel_capture',0);
		projectpath=get(handles.ac_project,'String');
		if get(handles.ac_pivcapture_save,'Value')==1 %check settings only when user wants to save data
			imageamount=str2double(get(handles.ac_imgamount,'String'));
			capture_ok=acquisition.check_project_path(projectpath,'double_images');
		else
			imageamount=inf; %run forever if user doesnt want to save images
			capture_ok=1;
		end
		%Camera fps
		ac_fps_value=get(handles.ac_fps,'Value');
		ac_fps_str=get(handles.ac_fps,'String');
		cam_fps=str2double(ac_fps_str(ac_fps_value));
		ac_ROI_realtime=gui.retr('ac_ROI_realtime');
		do_realtime=gui.retr('do_realtime');
		if isempty(do_realtime)
			do_realtime=0;
		end
		if capture_ok==1
			gui.put('expected_image_size',[])
			ac_ROI_general=gui.retr('ac_ROI_general');
			binning=gui.retr('binning');
			if isempty(binning)
				binning=1;
			end
			if isempty(ac_ROI_general)
				max_cam_res=gui.retr('max_cam_res');
				ac_ROI_general=[1 1 max_cam_res(1)/binning max_cam_res(2)/binning];
			end
			gui.put('capturing',1);
			if isinf(imageamount)
				gui.toolsavailable(0,'Starting PIV preview...')
			else
				gui.toolsavailable(0,'Starting PIV capture...')
			end
			gui.busy_hint_until_image % no strip / busy pointer anymore once the camera image is shown
			set(handles.ac_pivstop,'enable','on')
			set(handles.togglepair,'enable','on')
			set(handles.ac_serialstatus,'enable','on')
			set(handles.ac_laserstatus,'enable','on')
			set(handles.ac_lasertoggle,'enable','on')
			if isinf(imageamount) %zoom, sharpness, grid, calibration, displacement
				acquisition.set_capture_overlay_controls('piv_preview');
			else
				acquisition.set_capture_overlay_controls('piv_record');
			end


			%save capture configuration to mat file
			if ~isinf(imageamount)
				config_strings_selected=cell2mat(config_string);
				las_percent=str2double(get(handles.ac_power,'String'));
				pulse_sep=str2double(get(handles.ac_interpuls,'String'));
				binning=gui.retr('binning');
				OPTOcam_bits = acquisition.camera_bits(camera_type);
				recording_time=char(datetime('now'));
				logger_path = get(handles.ac_project,'String');
				if exist(logger_path,'dir') %only log when directory has been set up.
					timestamp=char(datetime('now'));
					if exist (fullfile(logger_path, 'acquisition_log.txt'),'file')~=2
						try
							logger_fid = fopen(fullfile(logger_path, 'acquisition_log.txt'), 'w');
							fprintf(logger_fid,'recording_time\tconfig_strings_selected\timageamount\tcam_fps\tpulse_sep\tlas_percent\tac_ROI_general\tbinning\tcam_bits');
							fprintf(logger_fid, '\n');
							fclose(logger_fid);
						catch
						end
					end
					try
						logger_fid = fopen(fullfile(logger_path, 'acquisition_log.txt'), 'a');
						fprintf(logger_fid, '%s', recording_time);
						fprintf(logger_fid, '\t');
						fprintf(logger_fid, '%s', config_strings_selected);
						fprintf(logger_fid, '\t');
						fprintf(logger_fid, '%s', num2str(imageamount));
						fprintf(logger_fid, '\t');
						fprintf(logger_fid, '%s', num2str(cam_fps));
						fprintf(logger_fid, '\t');
						fprintf(logger_fid, '%s', num2str(pulse_sep));
						fprintf(logger_fid, '\t');
						fprintf(logger_fid, '%s', num2str(las_percent));
						fprintf(logger_fid, '\t');
						fprintf(logger_fid, '%s', mat2str(ac_ROI_general));
						fprintf(logger_fid, '\t');
						fprintf(logger_fid, '%s', num2str(binning));
						fprintf(logger_fid, '\t');
						fprintf(logger_fid, '%s', num2str(OPTOcam_bits));
						fprintf(logger_fid, '\n');
						fclose(logger_fid);
					catch ME
						disp('Settings logger error:')
						disp(ME)
					end
				end
			end

			if strcmpi(config_string,'Nd:YAG (SimpleSync) + pco.pixelfly usb') || strcmpi(config_string,'Nd:YAG (SimpleSync) + pco.panda 26 DS') %setups without lD-PS
				set(handles.ac_power,'enable','on') %here, laser power can be adjusted while it is running.
			end
			if acquisition.capture_cameras == 1 %one lens controller: not for stereo acquisition
				set(handles.ac_lensctrl,'enable','on')
			end

			f = waitbar(0,'Initializing...');
			%if any external device is activated for automatic control, then...
			if (~isempty(gui.retr('ac_enable_seeding1')) && gui.retr('ac_enable_seeding1') ~=0) || (~isempty(gui.retr('ac_enable_device1')) && gui.retr('ac_enable_device1') ~=0) || (~isempty(gui.retr('ac_enable_device2')) && gui.retr('ac_enable_device2') ~=0) || (~isempty(gui.retr('ac_enable_flowlab')) && gui.retr('ac_enable_flowlab') ~=0)
				acquisition.external_device_control(1); %starts activated devices
				waitbar(.15,f,'Starting external devices...');
				pause(0.5)
				waitbar(.33,f,'Starting external devices...');
				pause(0.5)
				if (~isempty(gui.retr('ac_enable_flowlab')) && gui.retr('ac_enable_flowlab') ~=0) %flowlab is activated
					%ask if flowlab was already running
					%if yes --> proceed, if not --> pause to wait for uniform flow velocity.
					flowlab_percent=gui.retr('flowlab_percent');
					if flowlab_percent ~= 0
						acquisition.external_device_control(1);
						%wait a variable time untl capturing...
						%slower velocities require more time to settle.
						time_to_wait = round(-7*flowlab_percent/100 + 10);
						for i=1:time_to_wait
							waitbar(.4 + 0.6*(i/time_to_wait),f,'Waiting for flow stabilization...');
							pause(1)
						end
					end
				end
			end
			if strcmpi(config_string,'Nd:YAG (SimpleSync) + pco.pixelfly usb') || strcmpi(config_string,'Nd:YAG (SimpleSync) + pco.panda 26 DS') %setup withOUT LD-PS
				%Start-up sequence for normal Q-Switched laser
				waitbar(.5,f,'Starting laser...');
				gui.custom_msgbox('quest',getappdata(0,'hgui'),'Laser is armed','Pressing ''OK'' will start the laser.','modal',{'OK'},'OK');
				acquisition.control_simple_sync_serial(1,0);
				gui.put('laser_running',1);
				pause(1)
				waitbar(.6,f,'Starting laser...');
				pause(1)
				waitbar(.7,f,'Laser stabilization...');
				pause(1)
				waitbar(.85,f,'Starting camera...');
				pause(1)
				waitbar(1,f,'Starting camera...');
				pause(1)
				close(f)
			elseif strcmpi(config_string,'PIVlab LD-PS + pco.pixelfly usb') || strcmpi(config_string,'PIVlab LD-PS + pco.panda 26 DS')  || strcmpi(config_string,'PIVlab LD-PS + pco.edge 26 DS CLHS') %pco cameras with laser diode
				%Start-up sequence for PIVlab LD-PS (much quicker)
				waitbar(.01,f,'Starting laser...');
				close(f)
				las_percent=str2double(get(handles.ac_power,'String'));
				pulse_sep=str2double(get(handles.ac_interpuls,'String'));
				if strcmpi(gui.retr('sync_type'),'xmSync')
					f1exp_cam =floor(pulse_sep*las_percent/100)+1; %+1 because in the snychronizer, the cam expo is started 1 us before the ld pulse
				elseif strcmpi(gui.retr('sync_type'),'oltSync')
					f1exp_cam =floor(pulse_sep*las_percent/100);
					gui.put('f1exp_cam',f1exp_cam);
				end
				%                gui.custom_msgbox('quest',getappdata(0,'hgui'),'Laser is armed','Pressing ''OK'' will start the laser.','modal',{'OK'},'OK')
				%                acquisition.control_simple_sync_serial(1,0);
				%                gui.put('laser_running',1);
			elseif strcmpi(config_string,'PIVlab LD-PS + Chronos') || strcmpi(config_string,'PIVlab LD-PS + Basler acA2000-165um') || strcmpi(config_string,'PIVlab LD-PS + FLIR FFY-U3-16S2M') || strcmpi(config_string,'PIVlab LD-PS + OPTOcam') || strcmpi(config_string,'PIVlab LD-PS + OPTRONIS Cyclone') || strcmpi(config_string,'Webcam demo (no synchronizer)')%chronos and basler and flir and OPTOcam and OPTRONIS: Camera needs to be started first, afterwards the laser is enabled.
				close(f)
			end
			camera_type=gui.retr('camera_type');

			if strcmpi(config_string,'PIVlab LD-PS + pco.pixelfly usb') || strcmpi(config_string,'PIVlab LD-PS + pco.panda 26 DS') || strcmpi(config_string,'PIVlab LD-PS + pco.edge 26 DS CLHS')  %setup with LD-PS and pco
				%require a calculation of the exposure time which depends on the laser pulse length
				las_percent=str2double(get(handles.ac_power,'String'));
				pulse_sep=str2double(get(handles.ac_interpuls,'String'));
				if strcmpi(gui.retr('sync_type'),'xmSync')
					f1exp_cam =floor(pulse_sep*las_percent/100)+1; %+1 because in the snychronizer, the cam expo is started 1 us before the ld pulse
				elseif strcmpi(gui.retr('sync_type'),'oltSync')
					f1exp_cam =floor(pulse_sep*las_percent/100);
					gui.put('f1exp_cam',f1exp_cam);
				end
				disp(['camera exposure time = ' num2str(f1exp_cam)])
				if f1exp_cam < 6
					gui.custom_msgbox('warn',getappdata(0,'hgui'),'Exposure too short',['Exposure time of camera too low. Please increase laser energy or pulse distance.' sprintf('\n') 'Pulse_distance[µs] * laser_energy[%] must be >= 6 µs'],'modal');
				end
			else
				f1exp_cam=gui.retr('f1exp_cam');
			end
			if strcmpi(config_string,'PIVlab LD-PS + Chronos') %chronos
				%capture to camera RAM
				%zuerst:camera konfigurieren. Dann kamera starten. dann laser. nach laserstart warten und aufnahme beenden.dann laser aus
				cameraIP=gui.retr('Chronos_IP');
				acquisition.control_simple_sync_serial(0,0) %stop triggering when already running.
				[OutputError] = PIVlab_capture_chronos_synced_start(cameraIP,cam_fps); %prepare cam and start camera (waiting for trigger...)
				gui.custom_msgbox('quest',getappdata(0,'hgui'),'Laser is armed','Pressing ''OK'' will start the laser.','modal',{'OK'},'OK');
				acquisition.control_simple_sync_serial(1,0); gui.put('laser_running',1); %turn on laser
				[OutputError,ima,frame_nr_display] = PIVlab_capture_chronos_synced_capture(cameraIP,imageamount,cam_fps,do_realtime,ac_ROI_realtime); %capture n images, display livestream
			elseif strcmpi(config_string,'Nd:YAG (SimpleSync) + pco.pixelfly usb') || strcmpi(config_string,'Nd:YAG (SimpleSync) + pco.panda 26 DS') || strcmpi(config_string,'PIVlab LD-PS + pco.pixelfly usb') || strcmpi(config_string,'PIVlab LD-PS + pco.panda 26 DS') || strcmpi(config_string,'PIVlab LD-PS + pco.edge 26 DS CLHS')  %pco cameras
				PIVlab_capture_pco(imageamount,f1exp_cam,'Synchronizer',projectpath,binning,ac_ROI_general, camera_type);
				%                PIVlab_capture_pco(imageamount,f1exp_cam,'Synchronizer',projectpath,binning,[ac_ROI_general(1) ac_ROI_general(2) ac_ROI_general(3)/binning ac_ROI_general(4)/binning],camera_type);
			elseif strcmpi(config_string,'PIVlab LD-PS + Basler acA2000-165um')  %basler cameras
				[OutputError,basler_vid,frame_nr_display] = PIVlab_capture_basler_synced_start(imageamount,ac_ROI_general); %prepare cam and start camera (waiting for trigger...)
				gui.custom_msgbox('quest',getappdata(0,'hgui'),'Laser is armed','Pressing ''OK'' will start the laser.','modal',{'OK'},'OK');
				acquisition.control_simple_sync_serial(1,0); gui.put('laser_running',1); %turn on laser
				[OutputError,basler_vid] = PIVlab_capture_basler_synced_capture(basler_vid,imageamount,do_realtime,ac_ROI_realtime,frame_nr_display); %capture n images, display livestream
			elseif strcmpi(config_string,'PIVlab LD-PS + FLIR FFY-U3-16S2M')  %flir cameras
				[OutputError,flir_vid,frame_nr_display] = PIVlab_capture_flir_synced_start(imageamount,cam_fps); %prepare cam and start camera (waiting for trigger...)
				gui.custom_msgbox('quest',getappdata(0,'hgui'),'Laser is armed','Pressing ''OK'' will start the laser.','modal',{'OK'},'OK');
				acquisition.control_simple_sync_serial(1,0); gui.put('laser_running',1); %turn on laser
				[OutputError,flir_vid] = PIVlab_capture_flir_synced_capture(flir_vid,imageamount,do_realtime,ac_ROI_realtime,frame_nr_display); %capture n images, display livestream
			elseif strcmp(camera_type,'OPTOcam')  %OPTOcam 2/80
				OPTOcam_bits = acquisition.camera_bits(camera_type);
				try
					[OutputError,OPTOcam_vid,frame_nr_display] = PIVlab_capture_OPTOcam_synced_start(imageamount,ac_ROI_general,cam_fps,OPTOcam_bits,acquisition.capture_cameras); %prepare cam(s) and start (waiting for trigger...); OPTOcam_vid: one videoinput per camera
				catch ME
					PIVlab_capture_OPTOcam_capture_error(ME,'2_80'); %returns only if an OPTOcam 20/9 is connected instead (GUI switched to it)
					OutputError=1; OPTOcam_vid={}; frame_nr_display=[];
				end
				Error_Reason={};
				OPTOcam_settings_check = 1;
				max_fps_with_current_settings = inf;
				for cam_nr=1:numel(OPTOcam_vid) %stereo: the slower camera
					max_fps_with_current_settings = min(max_fps_with_current_settings, 1/((get(OPTOcam_vid{cam_nr}.Source,'SensorReadoutTime') + get(OPTOcam_vid{cam_nr}.Source,'BslExposureStartDelay'))/1000/1000));
				end
				if OutputError ~= 0 %camera(s) not found: the message was shown already
					OPTOcam_settings_check = 0;
				elseif cam_fps > max_fps_with_current_settings
					OPTOcam_settings_check = 0;
					Error_Reason{end+1,1}='Frame rate too high for selected ROI and/or bit rate.';
					Error_Reason{end+1,1}=['With current settings, sensor max. fps is ' num2str(round(max_fps_with_current_settings,1)) ' fps'];
					Error_Reason{end+1,1}='Please make the ROI smaller, or decrease the frame rate.';
				end
				min_allowed_interframe = gui.retr('min_allowed_interframe');
				pulse_sep=str2double(get(handles.ac_interpuls,'String'));
				if pulse_sep < min_allowed_interframe
					OPTOcam_settings_check = 0;
					Error_Reason{end+1,1}='Pulse distance too small for current bit mode.';
					Error_Reason{end+1,1}=['In ' num2str(OPTOcam_bits) ' bit mode, the pulse distance must be at least ' num2str(min_allowed_interframe) ' µs.'];
					Error_Reason{end+1,1}='Please increase the pulse distance, or decrease the bit mode.';
				end
				if OPTOcam_settings_check == 1
					gui.custom_msgbox('quest',getappdata(0,'hgui'),'Laser is armed','Pressing ''OK'' will start the laser.','modal',{'OK'},'OK');
					acquisition.control_simple_sync_serial(1,0); gui.put('laser_running',1); %turn on laser
					[OutputError,OPTOcam_vid] = PIVlab_capture_OPTOcam_synced_capture(OPTOcam_vid,imageamount,do_realtime,ac_ROI_realtime,frame_nr_display,OPTOcam_bits); %capture n images, display livestream
				else
					if ~isempty(Error_Reason) && OutputError == 0 %camera not found / swapped: that message was shown already
						gui.custom_msgbox('error',getappdata(0,'hgui'),'',Error_Reason,'modal');
					end
					gui.put('cancel_capture',1);
					imageamount=inf; %will prevent saving of images
				end
			elseif strcmp(camera_type,'OPTOcam_2_80_v2')  %OPTOcam 2/80 v2 (one frame per trigger, like the 2/80)
				OPTOcam_bits = acquisition.camera_bits(camera_type);
				try
					[OutputError,OPTOcam_vid,frame_nr_display,max_fps_with_current_settings] = PIVlab_capture_OPTOcam_2_80_v2_synced_start(imageamount,ac_ROI_general,cam_fps,OPTOcam_bits,acquisition.capture_cameras); %prepare cam(s) and start (waiting for trigger on Line4); OPTOcam_vid: one videoinput per camera
				catch ME
					PIVlab_capture_OPTOcam_capture_error(ME,'2_80_v2'); %returns only if another OPTOcam model is connected instead (GUI switched to it)
					OutputError=1; OPTOcam_vid={}; frame_nr_display=[]; max_fps_with_current_settings=inf;
				end
				Error_Reason={};
				OPTOcam_settings_check = 1;
				if OutputError ~= 0 %camera(s) not found: the message was shown already
					OPTOcam_settings_check = 0;
				elseif cam_fps > max_fps_with_current_settings
					OPTOcam_settings_check = 0;
					Error_Reason{end+1,1}='Frame rate too high for selected ROI and/or bit rate.';
					Error_Reason{end+1,1}=['With current settings, sensor max. fps is ' num2str(round(max_fps_with_current_settings,1)) ' fps'];
					Error_Reason{end+1,1}='Please make the ROI smaller, or decrease the frame rate.';
				end
				min_allowed_interframe = gui.retr('min_allowed_interframe');
				pulse_sep=str2double(get(handles.ac_interpuls,'String'));
				if pulse_sep < min_allowed_interframe
					OPTOcam_settings_check = 0;
					Error_Reason{end+1,1}='Pulse distance too small for current bit mode.';
					Error_Reason{end+1,1}=['In ' num2str(OPTOcam_bits) ' bit mode, the pulse distance must be at least ' num2str(min_allowed_interframe) ' µs.'];
					Error_Reason{end+1,1}='Please increase the pulse distance, or decrease the bit mode.';
				end
				if OPTOcam_settings_check == 1
					gui.custom_msgbox('quest',getappdata(0,'hgui'),'Laser is armed','Pressing ''OK'' will start the laser.','modal',{'OK'},'OK');
					acquisition.control_simple_sync_serial(1,0); gui.put('laser_running',1); %turn on laser
					[OutputError,OPTOcam_vid] = PIVlab_capture_OPTOcam_2_80_v2_synced_capture(OPTOcam_vid,imageamount,do_realtime,ac_ROI_realtime,frame_nr_display,OPTOcam_bits); %capture n images, display livestream
				else
					if ~isempty(Error_Reason) && OutputError == 0 %camera not found / swapped: that message was shown already
						gui.custom_msgbox('error',getappdata(0,'hgui'),'',Error_Reason,'modal');
					end
					gui.put('cancel_capture',1);
					imageamount=inf; %will prevent saving of images
				end
			elseif strcmp(camera_type,'OPTOcam_20_9')  %OPTOcam 20/9 (double-frame mvPivShutter)
				OPTOcam_bits = acquisition.camera_bits(camera_type);
				pulse_sep=str2double(get(handles.ac_interpuls,'String'));
				las_percent=str2double(get(handles.ac_power,'String'));
				%shared double-frame timing model: delivers the ExposureTime that has to be programmed
				%into the camera and the pulse distances that are actually possible.
				T209 = PIVlab_capture_OPTOcam_20_9_timing(OPTOcam_bits,pulse_sep,las_percent);
				exposure1 = T209.exposure_set; %frame-1 exposure setting (quantised by the camera)
				%max_pair_rate is delivered by synced_start: the camera's mvResultingFrameRate freezes once the
				%double-frame mode is active, so it must be read inside synced_start before that mode is enabled.
				try
					[OutputError,OPTOcam_vid,frame_nr_display,max_pair_rate] = PIVlab_capture_OPTOcam_20_9_synced_start(imageamount,ac_ROI_general,cam_fps,OPTOcam_bits,exposure1,acquisition.capture_cameras); %prepare cam(s) and start (waiting for external triggers on Line4); OPTOcam_vid: one videoinput per camera
				catch ME
					PIVlab_capture_OPTOcam_capture_error(ME,'20_9'); %returns only if an OPTOcam 2/80 is connected instead (GUI switched to it)
					OutputError=1; OPTOcam_vid={}; frame_nr_display=[]; max_pair_rate=inf;
				end
				Error_Reason={};
				OPTOcam_settings_check = 1;
				if OutputError ~= 0 %camera not found: the message was shown already
					OPTOcam_settings_check = 0;
				end
				if cam_fps > max_pair_rate
					OPTOcam_settings_check = 0;
					Error_Reason{end+1,1}='Image-pair rate too high for the selected ROI and/or bit depth.';
					Error_Reason{end+1,1}=['With the current settings, the maximum is ' num2str(round(max_pair_rate,1)) ' pairs/s.'];
					Error_Reason{end+1,1}='Please make the ROI smaller, lower the frame rate, or use 8 bit.';
				end
				if pulse_sep > T209.max_interframe
					OPTOcam_settings_check = 0;
					Error_Reason{end+1,1}='Pulse distance too large for the double-frame mode.';
					Error_Reason{end+1,1}=['The length of the second frame exposure limits the pulse distance to about ' num2str(round(T209.max_interframe)) ' us.'];
					Error_Reason{end+1,1}='Please reduce the pulse distance.';
				end
				if T209.laser_period < 1
					%no laser pulse can fit: both pulses must sit in their own frame, and the camera's
					%timing jitter (trigger delay, exposure, frame gap) already uses up the whole distance.
					OPTOcam_settings_check = 0;
					Error_Reason{end+1,1}='Pulse distance too small for the double-frame mode.';
					Error_Reason{end+1,1}=['The camera timing jitter requires a pulse distance of at least ' num2str(T209.min_interframe_gui) ' us.'];
					Error_Reason{end+1,1}='Please increase the pulse distance.';
				end
				%No warning when the pulse length is capped: "Laser energy in %" means a fraction of the
				%maximum pulse length that is POSSIBLE for the current pulse distance and camera. The
				%resulting pulse length is shown next to "Pulse length:" in the GUI anyway.
				if OPTOcam_settings_check == 1
					gui.custom_msgbox('quest',getappdata(0,'hgui'),'Laser is armed','Pressing ''OK'' will start the laser.','modal',{'OK'},'OK');
					acquisition.control_simple_sync_serial(1,0); gui.put('laser_running',1); %turn on laser
					[OutputError,OPTOcam_vid] = PIVlab_capture_OPTOcam_20_9_synced_capture(OPTOcam_vid,imageamount,do_realtime,ac_ROI_realtime,frame_nr_display,OPTOcam_bits); %capture n images, display livestream
				else
					if ~isempty(Error_Reason) && OutputError == 0 %camera not found / swapped: that message was shown already
						gui.custom_msgbox('error',getappdata(0,'hgui'),'',Error_Reason,'modal');
					end
					gui.put('cancel_capture',1);
					imageamount=inf; %will prevent saving of images
				end
			elseif strcmpi(config_string,'PIVlab LD-PS + OPTRONIS Cyclone')  %OPTRONIS
				OPTRONIS_bits =gui.camera_setting('OPTRONIS_bits');
				if isempty (OPTRONIS_bits)
					OPTRONIS_bits=8;
				end

				camera_sub_type=gui.retr('camera_sub_type');
				is_bitflow = endsWith(camera_sub_type, '-bitflow');
				is_plus = startsWith(camera_sub_type, 'CyclonePlus'); %CyclonePlus cameras have their own driver files
				base_sub_type = strrep(camera_sub_type, '-bitflow', '');
				if OPTRONIS_bits==8
					switch base_sub_type
						case 'Cyclone-2-2000-M'
							if ~verLessThan('matlab','25')
								max_fps_with_current_settings = 10000;
							else
								max_fps_with_current_settings = 2000;
							end
						case 'Cyclone-1HS-3500-M'
							if ~verLessThan('matlab','25')
								max_fps_with_current_settings = 12200;
							else
								max_fps_with_current_settings = 3500;
							end
						case 'Cyclone-25-150-M'
							if ~verLessThan('matlab','25')
								max_fps_with_current_settings = 1000;
							else
								max_fps_with_current_settings = 145;
							end
						case 'CyclonePlus-25-M'
							max_fps_with_current_settings = 1000; %exact ROI dependent limit is checked in PIVlab_capture_OPTRONIS_plus_synced_start
						otherwise
							max_fps_with_current_settings=1111;
					end

				elseif OPTRONIS_bits==10
					switch base_sub_type
						case 'Cyclone-2-2000-M'
							if ~verLessThan('matlab','25')
								max_fps_with_current_settings = 10000;
							else
								max_fps_with_current_settings = 1760;
							end
						case 'Cyclone-1HS-3500-M'
							if ~verLessThan('matlab','25')
								max_fps_with_current_settings = 11180;
							else
								max_fps_with_current_settings = 3170;
							end
						case 'Cyclone-25-150-M'
							if ~verLessThan('matlab','25')
								max_fps_with_current_settings = 1000;
							else
								max_fps_with_current_settings = 149;
							end
						case 'CyclonePlus-25-M'
							max_fps_with_current_settings = 1000; %exact ROI dependent limit is checked in PIVlab_capture_OPTRONIS_plus_synced_start
						otherwise
							max_fps_with_current_settings=1111;
					end
				end
				OPTRONIS_settings_check = 1;
				Error_Reason={};
				if cam_fps > max_fps_with_current_settings
					OPTRONIS_settings_check = 0;
					Error_Reason{end+1,1}='Frame rate too high for selected bit rate.';
					Error_Reason{end+1,1}=['With current settings, sensor max. fps is ' num2str(round(max_fps_with_current_settings,1)) ' fps'];
					Error_Reason{end+1,1}='Please select a lower frame rate.';
				end
				if OPTRONIS_settings_check == 1
					if is_bitflow && is_plus
						[OutputError,OPTRONIS_vid,frame_nr_display] = PIVlab_capture_OPTRONIS_plus_bitflow_synced_start(imageamount,ac_ROI_general,cam_fps,OPTRONIS_bits);
					elseif is_bitflow
						[OutputError,OPTRONIS_vid,frame_nr_display] = PIVlab_capture_OPTRONIS_bitflow_synced_start(imageamount,ac_ROI_general,cam_fps,OPTRONIS_bits,acquisition.capture_cameras); %OPTRONIS_vid: one videoinput per camera
					elseif is_plus
						[OutputError,OPTRONIS_vid,frame_nr_display] = PIVlab_capture_OPTRONIS_plus_synced_start(imageamount,ac_ROI_general,cam_fps,OPTRONIS_bits);
					else
						[OutputError,OPTRONIS_vid,frame_nr_display] = PIVlab_capture_OPTRONIS_synced_start(imageamount,ac_ROI_general,cam_fps,OPTRONIS_bits);
					end %prepare cam and start camera (waiting for trigger...)
					pause(0.1) %make sure OPTRONIS is ready to capture.
					Error_Reason={};
				end

				%2166 mit 8 bit
				%1750 mit 10 bit


				min_allowed_interframe = gui.retr('min_allowed_interframe');
				pulse_sep=str2double(get(handles.ac_interpuls,'String'));
				if OPTRONIS_settings_check == 1
					gui.custom_msgbox('quest',getappdata(0,'hgui'),'Laser is armed','Pressing ''OK'' will start the laser.','modal',{'OK'},'OK');
					acquisition.control_simple_sync_serial(1,0); gui.put('laser_running',1); %turn on laser
					if is_bitflow && is_plus
						[OutputError,OPTRONIS_vid] = PIVlab_capture_OPTRONIS_plus_bitflow_synced_capture(OPTRONIS_vid,imageamount,do_realtime,ac_ROI_realtime,frame_nr_display,OPTRONIS_bits);
					elseif is_bitflow
						[OutputError,OPTRONIS_vid] = PIVlab_capture_OPTRONIS_bitflow_synced_capture(OPTRONIS_vid,imageamount,do_realtime,ac_ROI_realtime,frame_nr_display,OPTRONIS_bits);
					elseif is_plus
						[OutputError,OPTRONIS_vid] = PIVlab_capture_OPTRONIS_plus_synced_capture(OPTRONIS_vid,imageamount,do_realtime,ac_ROI_realtime,frame_nr_display,OPTRONIS_bits);
					else
						[OutputError,OPTRONIS_vid] = PIVlab_capture_OPTRONIS_synced_capture(OPTRONIS_vid,imageamount,do_realtime,ac_ROI_realtime,frame_nr_display,OPTRONIS_bits);
					end %capture n images, display livestream
				else
					gui.custom_msgbox('error',getappdata(0,'hgui'),'',Error_Reason,'modal');
					gui.put('cancel_capture',1);
					imageamount=inf; %will prevent saving of images
				end
			elseif strcmpi(config_string,'Webcam demo (no synchronizer)')
				gui.custom_msgbox('quest',getappdata(0,'hgui'),'Laser is armed (not really, just simulation)','Pressing ''OK'' will start the laser (not really, just simulation).','modal',{'OK'},'OK');
				[OutputError,frame_nr_display] = PIVlab_capture_webcam_piv_capture(imageamount,projectpath);
			end

			%disable external devices
			if (~isempty(gui.retr('ac_enable_seeding1')) && gui.retr('ac_enable_seeding1') ~=0) || (~isempty(gui.retr('ac_enable_device1')) && gui.retr('ac_enable_device1') ~=0) || (~isempty(gui.retr('ac_enable_device2')) && gui.retr('ac_enable_device2') ~=0) || (~isempty(gui.retr('ac_enable_flowlab')) && gui.retr('ac_enable_flowlab') ~=0)
				acquisition.external_device_control(0); % stops all external devices
			end

			if ~strcmpi(config_string,'PIVlab LD-PS + pco.pixelfly usb') && ~strcmpi(config_string,'PIVlab LD-PS + pco.panda 26 DS') && ~strcmpi(config_string,'PIVlab LD-PS + pco.edge 26 DS CLHS') &&  ~strcmpi(config_string,'Webcam demo (no synchronizer)') %setup without LD-PS and pco
				%disable laser after capture for every cam, except pco. Their capture code cannot be split into preparation / capture / save, so the synchronizer commands are inside their capture function.
				acquisition.control_simple_sync_serial(0,0);pause(0.1);acquisition.control_simple_sync_serial(0,0);
				gui.put('laser_running',0);
			end

			if strcmpi(config_string,'PIVlab LD-PS + Chronos') %chronos
				%when Chronos:save the images when finished recording to camera ram
				if ~isinf(imageamount) % when the nr. of images is inf, then dont save images. nr of images becomes inf when user selects to not save the images.
					PIVlab_capture_chronos_save (cameraIP,imageamount,projectpath,frame_nr_display)
				end
			end
			if strcmpi(config_string,'PIVlab LD-PS + Basler acA2000-165um') %basler
				if ~isinf(imageamount) % when the nr. of images is inf, then dont save images. nr of images becomes inf when user selects to not save the images.
					[OutputError] = PIVlab_capture_basler_save(basler_vid,imageamount,projectpath,frame_nr_display); %save the images from ram to disk.
				end
			end
			if strcmpi(config_string,'PIVlab LD-PS + FLIR FFY-U3-16S2M') %flir
				if ~isinf(imageamount) % when the nr. of images is inf, then dont save images. nr of images becomes inf when user selects to not save the images.
					[OutputError] = PIVlab_capture_flir_save(flir_vid,imageamount,projectpath,frame_nr_display); %save the images from ram to disk.
				end
			end
			if strcmp(camera_type,'OPTOcam') %OPTOcam 2/80
				if ~isinf(imageamount) % when the nr. of images is inf, then dont save images. nr of images becomes inf when user selects to not save the images.
					[OutputError,actually_saved_images] = PIVlab_capture_OPTOcam_save(OPTOcam_vid,imageamount,projectpath,frame_nr_display,OPTOcam_bits,cam_fps); %save the images from ram to disk.
					imageamount=actually_saved_images;
				end
			end
			if strcmp(camera_type,'OPTOcam_2_80_v2') %OPTOcam 2/80 v2
				if ~isinf(imageamount) % when the nr. of images is inf, then dont save images. nr of images becomes inf when user selects to not save the images.
					[OutputError,actually_saved_images] = PIVlab_capture_OPTOcam_2_80_v2_save(OPTOcam_vid,imageamount,projectpath,frame_nr_display,OPTOcam_bits,cam_fps); %save the images from ram to disk (stereo: cam1 / cam2).
					imageamount=actually_saved_images;
				end
			end
			if strcmp(camera_type,'OPTOcam_20_9') %OPTOcam 20/9
				if ~isinf(imageamount) % when the nr. of images is inf, then dont save images. nr of images becomes inf when user selects to not save the images.
					[OutputError,actually_saved_images] = PIVlab_capture_OPTOcam_20_9_save(OPTOcam_vid,imageamount,projectpath,frame_nr_display,OPTOcam_bits,cam_fps); %save the images from ram to disk (stereo: cam1 / cam2).
					imageamount=actually_saved_images;
				end
			end
			if strcmpi(config_string,'PIVlab LD-PS + OPTRONIS Cyclone') %OPTRONIS
				if ~isinf(imageamount) % when the nr. of images is inf, then dont save images. nr of images becomes inf when user selects to not save the images.
					if is_bitflow && is_plus
						[OutputError,actually_saved_images] = PIVlab_capture_OPTRONIS_plus_bitflow_save(OPTRONIS_vid,imageamount,projectpath,frame_nr_display,OPTRONIS_bits);
					elseif is_bitflow
						[OutputError,actually_saved_images] = PIVlab_capture_OPTRONIS_bitflow_save(OPTRONIS_vid,imageamount,projectpath,frame_nr_display,OPTRONIS_bits);
					elseif is_plus
						[OutputError,actually_saved_images] = PIVlab_capture_OPTRONIS_plus_save(OPTRONIS_vid,imageamount,projectpath,frame_nr_display,OPTRONIS_bits);
					else
						[OutputError,actually_saved_images] = PIVlab_capture_OPTRONIS_save(OPTRONIS_vid,imageamount,projectpath,frame_nr_display,OPTRONIS_bits);
					end %save the images from ram to disk.
					imageamount=actually_saved_images;
				end
			end
		
			%free the RAM of frames that were not saved (recording cancelled and "No" to saving, or out of memory):
			%otherwise they stay in RAM until the next recording
			try
				vids = imaqfind; %empty for cameras without the Image Acquisition Toolbox
			catch
				vids = [];
			end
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

			found_the_data=0;
			if gui.retr('cancel_capture')==0 && isfinite(imageamount) && imageamount > 0 %Inf = images were not saved, NaN = invalid image amount
				camera_type=gui.retr('camera_type');
				found_the_data=acquisition.push_recorded_to_GUI(camera_type,imageamount);
				if found_the_data==1
					gui.put('sessionpath',projectpath );
					set(handles.time_inp,'String',num2str(str2num(get(handles.ac_interpuls,'String'))/1000));
					serpo=getappdata(hgui,'serpo');
					export.save_session_function (projectpath,'PIVlab_Capture_Session.mat');
					gui.put('serpo',serpo); %Serpo gets inaccessible after savesession. Probably because there are a number of variables cleared to allow saving without crashing.
				else
					gui.displogo
				end
			end
		end
	end
else
	acquisition.pco_error_msgbox
end
gui.put('capturing',0);
gui.toolsavailable(1)
if exist('found_the_data','var') && found_the_data==1
	set (handles.remove_imgs,'enable','on');
end