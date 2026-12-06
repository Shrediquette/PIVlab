function [OutputError,OPTOcam_vid,frame_nr_display,max_fps] = PIVlab_capture_OPTOcam_2_80_v2_synced_start(nr_of_images,ROI_OPTOcam,frame_rate,bitmode,n_cameras)
%Prepares one OPTOcam 2/80 v2, or two for stereo acquisition (n_cameras = 2, both on the same trigger), for the
%PIV capture and starts them (waiting for the hardware trigger on Line4).
%Like the OPTOcam 2/80, the camera exposes one frame per trigger: the synchronizer sends two triggers per image
%pair (frame_rate = trigger rate in frames/s), the exposure fills the trigger period minus the blind time
%(PIVlab_capture_OPTOcam_2_80_v2_timing).
%OPTOcam_vid: cell array with one videoinput per camera ({1} = camera 1).
%max_fps: highest frame rate for the current ROI / bit depth / binning (stereo: of the slower camera).
%Recording and PIV preview (nr_of_images = Inf) both log the frames; synced_capture shows the latest frame with
%peekdata at a limited rate. No preview(): drawing every frame costs CPU time and can make the cameras skip
%frames (same approach as the OPTOcam 2/80 driver).
if nargin < 5
	n_cameras = 1;
end
hgui=getappdata(0,'hgui');
OutputError=0;
frame_nr_display=[];
max_fps=inf;
binning = getappdata(hgui,'binning'); %set with the "Binning" button
if isempty(binning)
	binning = 1;
end

%% Prepare cameras
[OPTOcam_vid,imaq_error] = PIVlab_capture_OPTOcam_2_80_v2_open(bitmode,n_cameras);
if imaq_error ~= 0
	OutputError=1;
	return
end
ROI_OPTOcam=[ROI_OPTOcam(1)-1,ROI_OPTOcam(2)-1,ROI_OPTOcam(3),ROI_OPTOcam(4)]; %0-based offset for the camera
T = PIVlab_capture_OPTOcam_2_80_v2_timing(bitmode,frame_rate);
exposure_time = T.exposure_set; %the laser pulses are placed for this value (PIVlab_calc_oltsync_timings)
for k=1:n_cameras
	max_fps = min(max_fps,configure_synced(OPTOcam_vid{k},exposure_time,ROI_OPTOcam,binning));
end
ROI_OPTOcam = OPTOcam_vid{1}.ROIPosition; %the ROI the camera uses (limited to its image size)

%% prepare axes
PIVlab_axis = gui.retr('pivlab_axis');
[image_handles,frame_nr_display] = acquisition.live_images(n_cameras,[ROI_OPTOcam(3) ROI_OPTOcam(4)],2^bitmode);
setappdata(hgui,'image_handles_OPTOcam_2_80_v2',image_handles);

%% display timing information
disp(['Maximum fps with current settings: ' num2str(round(max_fps,1)) ' fps.'])
disp(['Requested fps: ' num2str(frame_rate) ' fps.']);

%% start acquisition (waiting for trigger)
OPTOcam_frames_to_capture = nr_of_images*2; %Inf in PIV preview: synced_capture discards the frames continuously
for k=1:n_cameras
	OPTOcam_vid{k}.FramesPerTrigger = OPTOcam_frames_to_capture;
	flushdata(OPTOcam_vid{k});
	OPTOcam_vid{k}.ErrorFcn = @CustomIMAQErrorFcn;
	start(OPTOcam_vid{k});
end
caxis(PIVlab_axis,[0 2^bitmode]); %#ok<CAXIS>
pause(0.1); %make sure OPTOcam is ready...
for k=1:n_cameras
	status=[];
	while isempty(status) %make sure OPTOcam is ready...
		status=OPTOcam_vid{k}.Eventlog;
		pause(0.001)
	end
end
drawnow;
pause(0.05)

function max_fps = configure_synced(OPTOcam_vid,exposure_time,ROI_OPTOcam,binning)
%triggered camera for the PIV capture (stereo: the same settings for both cameras). No sensor standby (it
%delays the reaction to the trigger), no USB bandwidth limit.
OPTOcam_src = OPTOcam_vid.Source;
OPTOcam_src.DeviceLinkThroughputLimitMode = 'Off';
OPTOcam_vid.PreviewFullBitDepth='On';
OPTOcam_src.TriggerMode = 'Off'; %free running for the frame rate query below

%% Binning (set with the "Binning" button). Must be set BEFORE the ROI: the ROI is in binned pixels.
if OPTOcam_src.BinningHorizontal ~= binning || OPTOcam_src.BinningVertical ~= binning
	try
		OPTOcam_vid.ROIPosition = [0 0 OPTOcam_vid.VideoResolution]; %full frame first, so the (reused) camera accepts the new binning
	catch
	end
	OPTOcam_src.BinningHorizontalMode = 'Average'; %keeps the brightness (exposure and laser settings stay valid)
	OPTOcam_src.BinningVerticalMode = 'Average';
	OPTOcam_src.BinningHorizontal = binning; %1, 2 or 4
	OPTOcam_src.BinningVertical = binning;
	%MATLAB updates VideoResolution only when an acquisition starts. Without this, a larger ROI is rejected
	%after reducing the binning ("VideoResolution width exceeded").
	start(OPTOcam_vid); stop(OPTOcam_vid);
end
OPTOcam_vid.ROIPosition = PIVlab_capture_OPTOcam_2_80_v2_fit_roi(OPTOcam_vid,ROI_OPTOcam);
OPTOcam_src.ReverseX = 'False'; %orientation of the OPTOcam 2/80 v2 (no flip)
OPTOcam_src.ReverseY = 'False';
OPTOcam_gain = gui.camera_setting('OPTOcam_2_80_v2_gain');
if isempty(OPTOcam_gain)
	OPTOcam_gain = 0;
end
OPTOcam_src.Gain = OPTOcam_gain;

%% maximum frame rate for the current ROI / bit depth / binning: free running, very short exposure
try %the live image limits the frame rate (camera objects are reused): the trigger sets the rate here
	OPTOcam_src.AcquisitionFrameRateEnable = 'False';
catch
end
OPTOcam_src.ExposureMode = 'Timed';
OPTOcam_src.ExposureTime = 20;
try
	max_fps = OPTOcam_src.mvResultingFrameRate;
catch
	max_fps = inf;
end

%% hardware trigger on Line4, one frame per trigger
triggerconfig(OPTOcam_vid, 'hardware');
OPTOcam_src.TriggerSelector = 'FrameStart';
OPTOcam_src.TriggerSource = 'Line4'; %trigger input from the synchronizer
OPTOcam_src.TriggerActivation = 'RisingEdge';
OPTOcam_src.TriggerMode = 'mvLowLatency'; %measured: 7 us shorter blind time and 1 us instead of 6-7 us trigger jitter than 'On'
OPTOcam_src.ExposureTime = exposure_time;

%% camera timestamp in every frame: exact check for missing frames when saving (acquisition.chunk_timestamps)
try
	OPTOcam_src.ChunkModeActive = 'True';
	OPTOcam_src.ChunkSelector = 'Timestamp';
	OPTOcam_src.ChunkEnable = 'True';
catch
end

%% Line0 = ExposureActive output (used to measure timings/delays on the rig)
OPTOcam_src.LineSelector = 'Line0';
OPTOcam_src.LineSource = 'ExposureActive';
OPTOcam_src.LineInverter = 'False';

%% Line1 = AcquisitionActive output (used to signal activity on the camera LED and to turn off the fan)
OPTOcam_src.LineSelector = 'Line1';
OPTOcam_src.LineSource = 'AcquisitionActive';
OPTOcam_src.LineInverter = 'False';

function CustomIMAQErrorFcn(obj, event, varargin)
stop(obj)
hgui=getappdata(0,'hgui');
setappdata(hgui,'cancel_capture',1)

errID = 'imaq:imaqcallback:invalidSyntax';
errID2 = 'imaq:imaqcallback:zeroInputs';

switch nargin
	case 0
		error(message(errID2));
	case 1
		error(message(errID));
	case 2
		if ~isa(obj, 'imaqdevice') || ~isa(event, 'struct')
			error(message(errID));
		end
		if ~(isfield(event, 'Type') && isfield(event, 'Data'))
			error(message(errID));
		end
end

EventType = event.Type;
EventData = event.Data;
EventDataTime = EventData.AbsTime;
name = get(obj, 'Name');
fprintf('%s event occurred at %s for video input object: %s.\n', ...
	EventType, datestr(datetime(EventDataTime),13), name);
if strcmpi(EventType, 'error')
	fprintf('%s\n', EventData.Message);
end
if strcmpi(event.Data.MessageID,'imaq:imaqmex:outofmemory') || contains(lower(event.Data.Message),'memory') %also "insufficient free physical memory"	gui.custom_msgbox('error',getappdata(0,'hgui'),'Memory full','Out of memory. RAM is full, most likely, you need to lower the amount of frames to capture to fix this error.','modal');
else
	gui.custom_msgbox('error',getappdata(0,'hgui'),'Error','Image capture timeout. Most likely, memory is full and you need to lower the amount of frames to capture to fix this error. It is also possible that the synchronization cable is not plugged in correctly.','modal');
end
