%% Tests of the image acquisition with the OPTOcam 2/80 v2, one camera and stereo, without hardware
%
% Simulated cameras (unittests/mocks_imaq) with the model name of the 2/80 v2. Like the 2/80, the camera makes
% one frame per trigger: frame 2i-1 is A and frame 2i is B of image pair i. Every frame carries its trigger
% number and the device number in its first pixels (see test_acq_stereo_capture). The device listed first
% has the higher serial number: camera 1 of a stereo setup is device 2.
%
% Run with:
%   runtests('unittests/test_acq_2_80_v2.m')

function tests = test_acq_2_80_v2
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
helper_setup_once(testCase);
testCase.TestData.Mocks = fullfile(testCase.TestData.Root, 'unittests', 'mocks_imaq');
addpath(testCase.TestData.Mocks); % in front of the Image Acquisition Toolbox
end

function teardownOnce(testCase)
imaqreset(); % the simulated cameras (still on the path)
rmpath(testCase.TestData.Mocks);
helper_teardown_once(testCase);
end

function test_detected_and_configured(testCase)
% "PIVlab LD-PS + OPTOcam" with a 2/80 v2: own camera type, frame rates, timing limits, stereo possible
folder = new_folder(testCase, 'config');
h = start_capture_gui(folder, 1, 1, 8);
verifyEqual(testCase, gui.retr('camera_type'), 'OPTOcam_2_80_v2');
verifyEqual(testCase, gui.retr('max_cam_res'), [1936 1216]);
verifyEqual(testCase, get(h.ac_fps, 'String')', {'160' '100' '80' '60' '50' '25' '5'});
verifyEqual(testCase, gui.retr('blind_time'), 107, '8 bit');
verifyEqual(testCase, gui.retr('min_allowed_interframe'), 117);
verifyEqual(testCase, get(h.ac_stereo, 'Enable'), 'on', 'stereo acquisition possible');
% timing of the synchronizer: normal_shutter (two triggers per pair), exposure = period - blind time
[~, pin_string, cam_delay, frame_time] = PIVlab_calc_oltsync_timings('OPTOcam_2_80_v2', '', 8, 25, 350, 200, 50);
verifyEqual(testCase, cam_delay, 9);
verifyEqual(testCase, frame_time, 80000, 'two frames per cycle');
verifyNotEmpty(testCase, pin_string);
% 160 fps, 8 bit, 200 us, 100 %: exposure 6143 us; frame 1 ends at 9 + 6143 - 2 = 6150 us, frame 2 starts at
% 6250 + 11 = 6261 us (measured on the scope); pulses touch these edges, centres 200 us apart
[~, pin_string] = PIVlab_calc_oltsync_timings('OPTOcam_2_80_v2', '', 8, 160, 350, 200, 100);
verifyEqual(testCase, pin_string, '0,6143,6250,12393:6061,6150,6261,6350');
[~, pin_string] = PIVlab_calc_oltsync_timings('OPTOcam_2_80_v2', '', 8, 160, 350, 200, 50);
verifyEqual(testCase, pin_string, '0,6143,6250,12393:6084,6127,6284,6327', '50 %: half of the longest pulse, same centres');
end

function test_settings_12_bit(testCase)
% settings window: 12 bit -> longer blind time; gain as a number, clamped to 0..48 dB
folder = new_folder(testCase, 'settings');
start_capture_gui(folder, 1, 1, 8);
acquisition.camera_setup_Callback;
fh = findobj('tag', 'OPTOcam_2_80_v2_control_window');
verifyNotEmpty(testCase, fh, 'settings window of the 2/80 v2');
set(findobj(fh, 'tag', 'bitdepth'), 'Value', 2); % 12
set(findobj(fh, 'tag', 'gain'), 'String', '60');
apply = findobj(fh, 'tag', 'apply_btn');
apply.Callback(apply, []);
verifyEqual(testCase, gui.camera_setting('OPTOcam_2_80_v2_bits'), 12);
verifyEqual(testCase, gui.camera_setting('OPTOcam_2_80_v2_gain'), 48, 'gain clamped');
verifyEqual(testCase, gui.retr('blind_time'), 133, '12 bit');
verifyEqual(testCase, gui.retr('min_allowed_interframe'), 143);
gui.set_camera_setting('OPTOcam_2_80_v2_bits', 8);
gui.set_camera_setting('OPTOcam_2_80_v2_gain', 0);
end

function test_stereo_recording(testCase)
% PIV capture with two cameras: camera 1 / 2 in cam1 / cam2, A/B in trigger order; camera settings
folder = new_folder(testCase, 'recording');
h = start_capture_gui(folder, 2, 2, 8);
set(h.ac_pivcapture_save, 'Value', 1);
set(h.ac_imgamount, 'String', '10');
acquisition.piv_capture_Callback;
for k = 1:2
    for i = 1:10
        A = imread(fullfile(folder, sprintf('cam%d', k), sprintf('PIVlab_%04d_A.tif', i - 1)));
        B = imread(fullfile(folder, sprintf('cam%d', k), sprintf('PIVlab_%04d_B.tif', i - 1)));
        verifyEqual(testCase, [trigger_of(A) trigger_of(B)], [2 * i - 1, 2 * i], sprintf('camera %d, pair %d: triggers', k, i));
        verifyEqual(testCase, double(A(1, 3)), 3 - k, sprintf('camera %d: device', k)); % camera 1 = device 2
    end
end
verifyEqual(testCase, gui.retr('stereomode'), 1, 'opened in stereo mode');
for k = 1:2
    vid = imaqfind('Tag', sprintf('OPTOcam_2_80_v2_cam%d', k));
    src = vid{1}.Source;
    verifyEqual(testCase, {src.TriggerMode, src.TriggerSource, src.TriggerActivation, src.ReverseX, src.ReverseY, src.DeviceLinkThroughputLimitMode}, ...
        {'mvLowLatency', 'Line4', 'RisingEdge', 'False', 'False', 'Off'}, sprintf('camera %d: trigger, orientation, USB', k));
    verifyEqual(testCase, src.ExposureTime, floor(1e6 / 25) - 107, sprintf('camera %d: exposure = period - blind time', k));
    verifyEqual(testCase, vid{1}.VideoFormat, 'Mono8');
    verifyEqual(testCase, src.ChunkModeActive, 'True', 'camera timestamps for the missing-frame check');
end
verifyEqual(testCase, gui.retr('capture_missing_frames'), [0 0], 'no missing frames');
verifyEqual(testCase, gui.camera_setting('OPTOcam_2_80_v2_stereo_serials'), {'FF000001', 'FF000002'}, 'camera order saved');
end

function test_missed_trigger(testCase)
% camera 1 misses a trigger: found in the camera timestamps (chunk mode), message for the user
folder = new_folder(testCase, 'missed');
h = start_capture_gui(folder, 2, 2, 8);
reg = getappdata(0, 'mock_imaq');
reg.drop{2} = 7; % device 2 = camera 1
setappdata(0, 'mock_imaq', reg);
set(h.ac_pivcapture_save, 'Value', 1);
set(h.ac_imgamount, 'String', '10');
setappdata(0, 'PIVlabTestLastMessage', []);
acquisition.piv_capture_Callback;
verifyEqual(testCase, gui.retr('capture_missing_frames'), [1 0], 'missing frames per camera');
camera_times = gui.retr('capture_camera_times');
verifyNumElements(testCase, camera_times{1}, 20, 'camera timestamps of camera 1');
msg = getappdata(0, 'PIVlabTestLastMessage');
verifySubstring(testCase, msg.message, 'Camera 1: 1 frame is missing');
end

function test_one_camera_recording_12_bit(testCase)
% 2D, 12 bit: Mono12p, images in the project folder
folder = new_folder(testCase, 'mono');
h = start_capture_gui(folder, 1, 1, 12);
set(h.ac_pivcapture_save, 'Value', 1);
set(h.ac_imgamount, 'String', '5');
acquisition.piv_capture_Callback;
A = imread(fullfile(folder, 'PIVlab_0004_A.tif'));
verifyEqual(testCase, trigger_of(A) / 16, 9, '12 bit stretched to 16 bit');
vid = imaqfind('Tag', 'OPTOcam_2_80_v2_cam1');
verifyEqual(testCase, vid{1}.VideoFormat, 'Mono12p');
src = vid{1}.Source;
verifyEqual(testCase, src.ExposureTime, floor(1e6 / 25) - 133, '12 bit: longer blind time');
verifyFalse(testCase, isfolder(fullfile(folder, 'cam1')), 'no camera folders in 2D');
gui.set_camera_setting('OPTOcam_2_80_v2_bits', 8);
end

function test_live_image(testCase)
% live image: free running, at most 10 frames/s from the camera
folder = new_folder(testCase, 'live');
start_capture_gui(folder, 1, 1, 8);
run_with_check(@check_live, 1.5);
acquisition.calibcapture_Callback;
r = getappdata(0, 'v2_test');
verifyEqual(testCase, r.trigger_mode, 'Off');
verifyEqual(testCase, r.frame_rate_limit, {'True', 10});
verifyGreaterThan(testCase, r.frames_shown, 0, 'frames shown');
end

function check_live(~, ~)
vids = imaqfind('Tag', 'OPTOcam_2_80_v2_cam1');
src = vids{1}.Source;
ax = gui.retr('pivlab_axis');
img = findobj(ax, 'Type', 'image');
r.trigger_mode = src.TriggerMode;
r.frame_rate_limit = {src.AcquisitionFrameRateEnable, src.AcquisitionFrameRate};
r.frames_shown = getappdata(img(1), 'frames_shown');
setappdata(0, 'v2_test', r);
gui.put('cancel_capture', 1); % Stop
end

function test_no_mixed_stereo_pair(testCase)
% a 2/80 v2 and a Basler 2/80: no stereo pair (only two cameras of the same model)
folder = new_folder(testCase, 'mixed');
h = start_capture_gui(folder, 1, 1, 8);
reg = getappdata(0, 'mock_imaq');
reg.devices(2) = struct('name', 'OPTOcam 2/80', 'serial', '40000001', 'model', 'daA1920-160um');
reg.drop{2} = [];
reg.stale{2} = [];
setappdata(0, 'mock_imaq', reg);
set(h.ac_stereo, 'Value', 1);
acquisition.stereo_Callback;
verifyEqual(testCase, get(h.ac_stereo, 'Value'), 0, 'unticked again: only one 2/80 v2');
end

function test_binning_roi_limits(testCase)
% binning 2: ROI limits in binned pixels
folder = new_folder(testCase, 'binning');
start_capture_gui(folder, 1, 1, 8);
gui.put('binning', 2);
c = roi.get_roi_constraints('OPTOcam_2_80_v2', [1936 1216]);
verifyEqual(testCase, [c.sensor_w c.sensor_h], [968 608]);
verifyEqual(testCase, [c.step_x c.step_y c.step_w c.step_h], [8 4 8 4]);
verifyEqual(testCase, [c.min_w c.min_h], [128 8]);
gui.put('binning', 4);
c = roi.get_roi_constraints('OPTOcam_2_80_v2', [1936 1216]);
verifyEqual(testCase, [c.sensor_w c.sensor_h], [480 304], 'width in steps of 8 (as the camera reports)');
verifyEqual(testCase, [c.min_w c.min_h], [64 8]);
gui.put('binning', 1);
end

% -------------------------------------------------------------------------

function folder = new_folder(testCase, name)
folder = fullfile(testCase.TestData.Dir, name);
mkdir(folder);
end

function h = start_capture_gui(folder, n_connected, n_cameras, bits)
% PIVlab with the OPTOcam configuration (detected as 2/80 v2), 25 frames/s, ROI 320 x 240
mock_imaq_setup(n_connected, 25);
reg = getappdata(0, 'mock_imaq');
serials = {'FF000002', 'FF000001'};
for k = 1:n_connected
    reg.devices(k).name = ['MATRIX VISION GmbH VID164C_PID5533_' serials{k}];
    reg.devices(k).serial = serials{k};
    reg.devices(k).model = 'BF3-5M-0024BG'; % DeviceModelName of the 2/80 v2
end
setappdata(0, 'mock_imaq', reg);
helper_start_pivlab();
gui.set_camera_setting('OPTOcam_2_80_v2_bits', bits);
gui.set_camera_setting('OPTOcam_2_80_v2_stereo_serials', []);
h = gui.gethand;
set(h.ac_project, 'String', folder);
set(h.ac_config, 'Value', find(strcmp(h.ac_config.String, 'PIVlab LD-PS + OPTOcam')));
acquisition.select_capture_config_Callback(h.ac_config); % selected in the menu: the model is detected
set(h.ac_fps, 'Value', find(strcmp(h.ac_fps.String, '25')));
gui.put('ac_ROI_general', [1 1 320 240]);
set(h.ac_stereo, 'Value', double(n_cameras == 2));
end

function run_with_check(check_function, delay)
% hidden timer: check_function runs once after delay seconds
t = timer('ObjectVisibility', 'off', 'StartDelay', delay, 'TimerFcn', check_function, 'StopFcn', @delete_timer);
start(t);
end

function delete_timer(t, ~)
delete(t);
end

function n = trigger_of(frame)
n = double(frame(1, 1)) + 256 * double(frame(1, 2));
end
