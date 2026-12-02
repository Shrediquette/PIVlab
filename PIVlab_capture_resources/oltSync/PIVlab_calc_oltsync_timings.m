function [timing_table, pin_string, cam_delay, frame_time] = PIVlab_calc_oltsync_timings(camera_type,camera_sub_type,bitrate,framerate,exposure_time,interframe,laser_energy)

%only relevant for pco:
%exposure_time is also known as f1exp_cam
%f1exp_cam is calculated as      floor(pulse_sep*las_percent/100)+1; %+1 because in the snychronizer, the cam expo is started 1 us before the ld pulse
%it has therefore the length of the laser pulse

if strcmp(camera_type,'pco_pixelfly') || strcmp(camera_type,'pco_panda') || strcmp(camera_type,'pco_edge26') || strcmp(camera_type,'OPTOcam_20_9')
	camera_principle='double_shutter'; %OPTOcam 20/9 uses a sensor-native double frame (like the pco cameras)
else
	camera_principle='normal_shutter';
end

if strcmp(camera_type,'OPTOcam')
	if isempty(bitrate)
		bitrate=8;
	end
	if bitrate == 8
		blind_time=44;
		cam_delay=17;
	else
		blind_time=96;
		cam_delay=32;
	end
end

if strcmp(camera_type,'OPTOcam_2_80_v2')
	T280v2 = PIVlab_capture_OPTOcam_2_80_v2_timing(bitrate); %normal_shutter, constants in one place
	blind_time = T280v2.blind_time;
	cam_delay = T280v2.cam_delay;
end

if strcmp(camera_type,'pco_pixelfly')
	blind_time=2;
	cam_delay=3;
end

if strcmp(camera_type,'OPTOcam_20_9')
	%All OPTOcam 20/9 double-frame timing constants (measured on Line0 = ExposureActive vs
	%Line4 = trigger) and the pulse placement live in ONE place, so that the synchronizer
	%timing and the camera exposure setting can never drift apart:
	T209 = PIVlab_capture_OPTOcam_20_9_timing(bitrate,interframe,laser_energy);
	blind_time = T209.gap;      %gap between frame 1 and frame 2 [us] (measured, constant)
	cam_delay  = T209.D_min;    %minimum (best case) trigger delay [us] (measured)
end

if strcmp(camera_type,'pco_panda')
	blind_time=2;
	cam_delay=3;
end

if strcmp(camera_type,'pco_edge26')
    blind_time=2;
	cam_delay=2;
end

if strcmp(camera_type,'chronos')
	blind_time=8;
	cam_delay=4;
end

if strcmp(camera_type,'basler')
	blind_time=130;
	cam_delay=10;
end

if strcmp(camera_type,'flir')
	blind_time=425;
    cam_delay=50;
end

if strcmp(camera_type,'OPTRONIS')
    if isempty(camera_sub_type)
        camera_sub_type=''; %empty string
    end
    switch camera_sub_type
        case {'Cyclone-2-2000-M', 'Cyclone-2-2000-M-bitflow'}
            if isempty(bitrate)
                bitrate=8;
            end
            if bitrate == 8
                blind_time=8;
                cam_delay=3;
            end
            if bitrate == 10
                blind_time=8;
                cam_delay=3;
            end
        case 'Cyclone-1HS-3500-M'
            blind_time=3;
            cam_delay=3;
        case {'Cyclone-25-150-M', 'Cyclone-25-150-M-bitflow'}
            blind_time=27;
            cam_delay=3;
        case {'CyclonePlus-25-M', 'CyclonePlus-25-M-bitflow'}
            blind_time=27; %same values as the Cyclone-25-150-M
            cam_delay=3;
        otherwise
            gui.custom_msgbox('error',getappdata(0,'hgui'),'Error','This camera sub type is not known.','modal');
            blind_time=8;
            cam_delay=3;
    end
end

if strcmp(camera_principle,'normal_shutter')
	frame_time = 1/framerate*1000^2 * 2; %the frame_time is twice the camera period, because every 2 frames, the whole cycle repeats itself.
	cam_period=frame_time/2 - blind_time; %maximum exposure of camera;
	laser_period=interframe*laser_energy/100; % laser on time of laser pulse

	max_laser_period = 0.5*(frame_time/2); % laser duty cycle limited to 50%
	if laser_period > max_laser_period
		laser_period = max_laser_period;
	end
	
	if strcmp(camera_type,'OPTOcam_2_80_v2')
		%% OPTOcam 2/80 v2: the pulses lie only where the frames really expose (measured, see
		% PIVlab_capture_OPTOcam_2_80_v2_timing): frame 1 ends at the earliest cam_delay + ExposureTime -
		% exposure_short after trigger 1, frame 2 starts at the latest cam_delay_max after trigger 2 (the pin
		% string rounds the trigger time). The pulse centres lie symmetric around the middle of that gap, one
		% pulse distance apart. Laser energy in % = fraction of the longest pulse that fits (as for the 20/9):
		% at 100 % the pulses touch the gap. Edges in whole us (synchronizer resolution), rounded towards the
		% inside of the pulse: both pulses have the same fraction, so the pulse distance stays exact.
		T280v2 = PIVlab_capture_OPTOcam_2_80_v2_timing(bitrate,framerate);
		frame1_end = T280v2.cam_delay + T280v2.exposure_set - T280v2.exposure_short;
		frame2_start = round(frame_time/2) + T280v2.cam_delay_max;
		gap_middle = (frame1_end + frame2_start)/2;
		longest_pulse = min(interframe - (frame2_start - frame1_end), max_laser_period); %laser duty cycle limited to 50 %
		pulse_length = longest_pulse*laser_energy/100;
		laserpulse1_on =  ceil(gap_middle - interframe/2 - pulse_length/2);
		laserpulse1_off = floor(gap_middle - interframe/2 + pulse_length/2);
		laserpulse2_on =  ceil(gap_middle + interframe/2 - pulse_length/2);
		laserpulse2_off = floor(gap_middle + interframe/2 + pulse_length/2);
		laserpulse1_off = max(laserpulse1_off,laserpulse1_on); %pulse distance too small for the laser energy: no light
		laserpulse2_off = max(laserpulse2_off,laserpulse2_on);
	else
		laserpulse1_on =  cam_period - interframe/2 - laser_period/2 + blind_time + cam_delay;
		laserpulse1_off = cam_period - interframe/2 + laser_period/2 + cam_delay;
		laserpulse2_on =  cam_period + interframe/2 - laser_period/2 + blind_time + cam_delay;
		laserpulse2_off = cam_period + interframe/2 + laser_period/2 + cam_delay;
	end

	pin1_times=[      0             cam_period         frame_time/2      frame_time/2 + cam_period]; %camera
	pin2_times=[laserpulse1_on    laserpulse1_off    laserpulse2_on           laserpulse2_off     ]; %laser

elseif strcmp(camera_principle,'double_shutter')
	frame_time = 1/framerate*1000^2; %the frame_time is the camera period, because every frame, the whole cycle repeats itself.
	if strcmp(camera_type,'OPTOcam_20_9')
		%% OPTOcam 20/9: ONE trigger makes the sensor expose the whole image pair.
		% Pulse placement (and the matching camera exposure) comes from the shared timing model,
		% see PIVlab_capture_OPTOcam_20_9_timing.m for the measured constants and the geometry.
		laserpulse1_on  = T209.pulse1_on;
		laserpulse1_off = T209.pulse1_off;
		laserpulse2_on  = T209.pulse2_on;
		laserpulse2_off = T209.pulse2_off;
		cam_period      = ceil(frame_time / 4); %camera trigger high time; only the rising edge starts the pair. --> 25 % duty cycle only necessary to have the LED on the camera be bright enough.
	else
		cam_period=exposure_time+cam_delay; %exposure of the first frame;
		laser_period=interframe*laser_energy/100; % laser on time of laser pulse

		max_laser_period = 0.5*(frame_time/2); % laser duty cycle limited to 50%
		if laser_period > max_laser_period
			laser_period = max_laser_period;
		end

		laserpulse1_on =  cam_delay + blind_time/2; %+(interframe - laser_period)/2;
		laserpulse1_off = cam_delay + laser_period - blind_time/2; %+(interframe - laser_period)/2;
		laserpulse2_on =  cam_delay + interframe + blind_time/2;%+(interframe - laser_period)/2;
		laserpulse2_off = cam_delay + interframe + laser_period - blind_time/2;%+(interframe - laser_period)/2;
	end

	pin1_times=[      0             cam_period                   ]; %double shutter camera: only first frame is triggered, second frame is triggered by the camera automatically
	pin2_times=[laserpulse1_on    laserpulse1_off    laserpulse2_on           laserpulse2_off     ]; %laser
end

%% generate timing table from pulse timings
amount_pins = 2; %currently signals only for pin1_times and pin2_times
longest_pulse_train = max([numel(pin1_times) numel(pin2_times)]);
timing_table=cell(amount_pins,longest_pulse_train);  %rows: pins; cols:timings
for i=1:amount_pins
	for j=1:longest_pulse_train
		element_length=eval(['numel(pin' int2str(i) '_times);']);
		if element_length>=j
			eval(['timing_table{i,j}=pin' int2str(i) '_times(j);']);
		end
	end
end

%% generate string with pin timings from timing_table
pin_string = '';
for i=1:amount_pins
	for j=1:longest_pulse_train
		if ~isempty(timing_table{i,j})
			if j~=1
				pin_string = [pin_string ','];
			end
			pin_string = [pin_string int2str(timing_table{i,j})];
        end
    end
    if i~=amount_pins
        pin_string = [pin_string ':'];
    end
end

%send_string=['sequence:' int2str(frame_time) ':0,0:' pin_string]
