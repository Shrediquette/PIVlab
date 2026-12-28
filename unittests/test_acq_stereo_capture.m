%% Tests of the image acquisition with the OPTOcam 2/80, one camera and stereo (two cameras), without hardware
%
% Simulated cameras (unittests/mocks_imaq: videoinput, imaqhwinfo, imaqfind, imaqreset) replace the Image
% Acquisition Toolbox. They make frames at the trigger rate (hardware trigger) or the live frame rate; every
% frame carries its trigger number and the device number in its first pixels, so the tests can check which
% camera and which trigger ended up in which file. Without a synchronizer connection, the laser commands of
% PIVlab do nothing. While the live image or the capture loop runs, a hidden timer checks the display and
% then stops it (like the Stop / Abort buttons).
% The device listed first has the higher serial number: camera 1 of a stereo setup is device 2.
%
% Run with:
%   runtests('unittests/test_acq_stereo_capture.m')

function tests = test_acq_stereo_capture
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

function test_stereo_checkbox(testCase)
% "Stereo (2 cameras)": only for the OPTOcam 2/80, only with two cameras connected; RAM check for both
folder = new_folder(testCase, 'checkbox');
h = start_capture_gui(folder, 1, 1);
verifyEqual(testCase, get(h.ac_stereo, 'Enable'), 'on', 'OPTOcam 2/80: checkbox enabled');
set(h.ac_stereo, 'Value', 1);
acquisition.stereo_Callback;
verifyEqual(testCase, get(h.ac_stereo, 'Value'), 0, 'one camera connected: unticked again');
mock_imaq_setup(2, 80);
set(h.ac_stereo, 'Value', 1);
acquisition.stereo_Callback;
verifyEqual(testCase, get(h.ac_stereo, 'Value'), 1, 'two cameras connected');
verifyEqual(testCase, acquisition.capture_cameras, 2);
% RAM: an image amount that fits for one camera, but not for two
set(h.ac_pivcapture_save, 'Value', 1);
max_pairs = PIVlab_capture_max_possible_images(gui.retr('ac_ROI_general'), 8);
set(h.ac_imgamount, 'String', int2str(round(0.75 * max_pairs)));
setappdata(0, 'PIVlabTestLastMessage', []);
acquisition.image_amount_Callback;
stereo_color = get(h.ac_imgamount, 'BackgroundColor');
msg = getappdata(0, 'PIVlabTestLastMessage');
verifyEqual(testCase, msg.title, 'Not enough RAM', 'stereo: message box');
verifySubstring(testCase, msg.message, int2str(round(0.75 * max_pairs)));
verifySubstring(testCase, msg.message, 'both cameras');
recommended = str2double(regexp(msg.message, '(\d+) double images\.$', 'tokens', 'once'));
verifyLessThan(testCase, abs(recommended - max_pairs/2), 0.01 * max_pairs + 5, 'recommendation: half of one camera');
setappdata(0, 'PIVlabTestLastMessage', []);
set(h.ac_stereo, 'Value', 0);
acquisition.image_amount_Callback;
mono_color = get(h.ac_imgamount, 'BackgroundColor');
verifyNotEqual(testCase, stereo_color, mono_color, 'stereo: the image amount is marked (RAM of two cameras)');
verifyEmpty(testCase, getappdata(0, 'PIVlabTestLastMessage'), 'one camera: fits, no message');
% another camera: unticked and disabled
set(h.ac_stereo, 'Value', 1);
set(h.ac_config, 'Value', find(strcmp(h.ac_config.String, 'PIVlab LD-PS + pco.edge 26 DS CLHS'))); % a camera without stereo
acquisition.select_capture_config_Callback;
verifyEqual(testCase, get(h.ac_stereo, 'Value'), 0);
verifyEqual(testCase, get(h.ac_stereo, 'Enable'), 'off');
verifyEqual(testCase, acquisition.capture_cameras, 1);
end

function test_stereo_live_image(testCase)
% live image of both cameras side by side: camera order by serial number, overlays per camera, display rate,
% snapshot and Save into cam1 / cam2
folder = new_folder(testCase, 'live');
h = start_capture_gui(folder, 2, 2);
set(h.ac_displ_sharp, 'Value', 1); % the live image takes the overlays from these checkboxes
set(h.ac_displ_grid, 'Value', 1);
set(h.calib_dolivedetect, 'Value', 1); % unticked at the start: Sharpness and Calibration exclude each other
run_with_check(@check_live, 2);
acquisition.calibcapture_Callback;
r = getappdata(0, 'stereo_capture_test');
verifyEqual(testCase, r.n_images, 2, 'two camera images');
verifyEqual(testCase, r.cameras, [1 2]);
verifyEqual(testCase, r.x_offset, [0 320 + round(0.03 * 320)], 'camera 2 right of camera 1');
verifyEqual(testCase, r.cdata_size, [240 320; 240 320], 'live image: full resolution');
verifyEqual(testCase, r.device_shown, [2 1], 'camera 1 = lower serial number (device 2)');
verifyEqual(testCase, r.labels, 2, 'labels Camera 1 / Camera 2');
verifyEqual(testCase, r.sharpness_texts, 2 * 5, 'per camera: sharpness text, 3 particle diameters (left / centre / right), caption');
verifyEqual(testCase, r.region_diameters, 6, 'a diameter in every column');
% mock particles: single pixels blurred with sigma 1 px -> 4 * sqrt(1 - 1/12) = 3.8 px
verifyEqual(testCase, r.median_diameter, 4, 'AbsTol', 0.5); % about 3.8 px, shown in whole pixels
verifyEqual(testCase, r.grid_lines, 12);
verifyFalse(testCase, r.charuco_cam1 || r.charuco_cam2, 'no ChArUco detection: Calibration was unticked by Sharpness');
verifyEqual(testCase, get(h.calib_dolivedetect, 'Value'), 0, 'Calibration unticked');
verifyLessThanOrEqual(testCase, r.display_rate, 10);
verifyEqual(testCase, r.frame_rate_limit, {'True', 20}, 'live image: at most 20 frames/s from the camera');
verifyTrue(testCase, isfile(fullfile(folder, 'cam1', 'PIVlab_snapshot (0).tif')), 'snapshot camera 1');
verifyTrue(testCase, isfile(fullfile(folder, 'cam2', 'PIVlab_snapshot (0).tif')), 'snapshot camera 2');
caliimg = gui.retr('caliimg');
verifyTrue(testCase, iscell(caliimg) && numel(caliimg) == 2, 'last images of both cameras');
evt.Source.Tag = 'ac_calibsave';
acquisition.camera_stop_Callback([], evt);
I1 = imread(fullfile(folder, 'cam1', 'PIVlab_calibration (0).tif'));
I2 = imread(fullfile(folder, 'cam2', 'PIVlab_calibration (0).tif'));
verifyEqual(testCase, double([I1(1, 3) I2(1, 3)]), [2 1] * 16, 'Save: camera 1 / 2 in cam1 / cam2 (12 bit stretched to 16 bit)');
verifyEqual(testCase, r.lens_control, 'off', 'no lens control in stereo mode');
end

function check_live(~, ~)
% runs while the live image is shown
r = struct();
ax = gui.retr('pivlab_axis');
imgs = findobj(ax, 'Type', 'image');
r.n_images = numel(imgs);
cams = zeros(1, numel(imgs));
for i = 1:numel(imgs)
    cams(i) = getappdata(imgs(i), 'camera');
end
[~, order] = sort(cams);
imgs = imgs(order);
r.cameras = sort(cams);
for k = 1:numel(imgs)
    r.x_offset(k) = getappdata(imgs(k), 'x_offset');
    r.cdata_size(k, :) = size(imgs(k).CData);
    frame = getappdata(imgs(k), 'frame');
    r.device_shown(k) = double(frame(1, 3));
end
r.display_rate = getappdata(imgs(1), 'max_display_rate');
r.labels = numel(findobj(ax, 'Tag', 'capture_camera_label'));
texts = findobj(ax, 'Type', 'text', 'tag', 'sharpness_display_text');
tries = getappdata(0, 'stereo_capture_test_tries');
if isempty(tries)
    tries = 0;
end
if numel(texts) ~= 10 && tries < 10
    % the timer fired while the overlay was redrawn (old texts deleted, new ones not all drawn yet): read again
    setappdata(0, 'stereo_capture_test_tries', tries + 1);
    run_with_check(@check_live, 0.3);
    return
end
if isappdata(0, 'stereo_capture_test_tries')
    rmappdata(0, 'stereo_capture_test_tries');
end
r.sharpness_texts = numel(texts);
values = [];
for i = 1:numel(texts)
    if ischar(texts(i).String) % region labels; the summary is a cell (several lines)
        value = str2double(strtok(texts(i).String));
        if ~isnan(value)
            values(end+1) = value; %#ok<AGROW>
        end
    end
end
r.region_diameters = numel(values);
r.median_diameter = median(values);
r.grid_lines = numel(findobj(ax, 'tag', 'capture_grid'));
r.charuco_cam1 = ~isempty(findobj(ax, 'tag', 'charucolabel_status_cam1')); % status block of the live detection per camera
r.charuco_cam2 = ~isempty(findobj(ax, 'tag', 'charucolabel_status_cam2'));
vids = imaqfind('Tag', 'OPTOcam_cam1'); % a cell array, as with the real toolbox
src = vids{1}.Source;
r.frame_rate_limit = {src.AcquisitionFrameRateEnable, src.AcquisitionFrameRate};
h = gui.gethand;
r.lens_control = get(h.ac_lensctrl, 'Enable');
acquisition.camera_snapshot_Callback;
setappdata(0, 'stereo_capture_test', r);
gui.put('cancel_capture', 1); % Stop
end

function test_stereo_recording(testCase)
% PIV capture with two cameras: images of camera 1 / 2 in cam1 / cam2 (A/B in trigger order), then opened in
% stereo mode, session saved; camera settings as for one camera
folder = new_folder(testCase, 'recording');
h = start_capture_gui(folder, 2, 2);
gui.switchui('multip24'); % Image Acquisition panel (the CAM button check at the end)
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
verifyEqual(testCase, numel(gui.retr('filepath')), 20, 'camera 1: 10 pairs');
state = gui.retr('stereo_cam_state');
verifyEqual(testCase, numel(state{2}.filepath), 20, 'camera 2: 10 pairs');
verifyTrue(testCase, contains(state{2}.filepath{1}, [filesep 'cam2' filesep]), 'camera 2 from cam2');
verifyTrue(testCase, isfile(fullfile(folder, 'PIVlab_Capture_Session.mat')), 'session saved');
for k = 1:2
    vid = imaqfind('Tag', sprintf('OPTOcam_cam%d', k));
    src = vid{1}.Source;
    verifyEqual(testCase, {src.TriggerMode, src.TriggerSource, src.LineSelector, src.LineSource, src.LineMode, src.AcquisitionFrameRateEnable}, ...
        {'On', 'Line2', 'Line4', 'ExposureActive', 'Output', 'False'}, sprintf('camera %d: trigger and exposure output', k));
end
verifyEqual(testCase, gui.camera_setting('OPTOcam_stereo_serials'), {'40000001', '40000002'}, 'camera order saved');
% CAM button after the recording (Image Acquisition panel still open): camera switch of the loaded stereo images
verifyEqual(testCase, char(get(h.multip24, 'Visible')), 'on', 'Image Acquisition panel still open');
verifyEqual(testCase, get(h.stereo_camera_toggle, 'String'), 'CAM 1', 'CAM button: camera switch');
stereo.camera_toggle_Callback;
verifyEqual(testCase, gui.retr('stereo_active_camera'), 2, 'CAM button switches to camera 2');
verifyEqual(testCase, get(h.stereo_camera_toggle, 'String'), 'CAM 2');
end

function test_stereo_recording_missed_trigger(testCase)
% one camera misses a trigger: the frame times differ, a message tells the user
folder = new_folder(testCase, 'missed');
h = start_capture_gui(folder, 2, 2);
reg = getappdata(0, 'mock_imaq');
reg.drop{2} = 7; % device 2 = camera 1
setappdata(0, 'mock_imaq', reg);
set(h.ac_pivcapture_save, 'Value', 1);
set(h.ac_imgamount, 'String', '10');
output = evalc('acquisition.piv_capture_Callback');
verifyTrue(testCase, contains(output, 'Camera 1: 1 frame is missing, the first one before image pair 4'), output);
verifyFalse(testCase, contains(output, 'Camera 2:'), output);
verifyEqual(testCase, gui.retr('capture_missing_frames'), [1 0], 'missing frames per camera');
A = imread(fullfile(folder, 'cam1', 'PIVlab_0003_A.tif'));
verifyEqual(testCase, trigger_of(A), 8, 'camera 1 skipped trigger 7');
end

function test_stereo_recording_incomplete_images(testCase)
% one camera delivers incomplete images (old buffer content, slow USB): found by the check of the displayed
% frames during the recording (5 per second), reported after saving
folder = new_folder(testCase, 'incomplete');
h = start_capture_gui(folder, 2, 2);
reg = getappdata(0, 'mock_imaq');
reg.stale{1} = 5:1000; % device 1 = camera 2
setappdata(0, 'mock_imaq', reg);
set(h.ac_pivcapture_save, 'Value', 1);
set(h.ac_imgamount, 'String', '60'); % 1.5 s at 80 fps
output = evalc('acquisition.piv_capture_Callback');
verifyTrue(testCase, contains(output, 'Camera 2 delivers incomplete images'), output);
verifyTrue(testCase, ~isempty(regexp(output, 'Camera 2: \d+ of \d+ checked images are incomplete', 'once')), output);
verifyFalse(testCase, contains(output, 'Camera 1:'), output);
counts = gui.retr('capture_incomplete_frames'); % [found; checked] per camera
verifyEqual(testCase, counts(1, 1), 0, 'camera 1 complete');
verifyGreaterThan(testCase, counts(1, 2), 0, 'camera 2 incomplete');
verifyGreaterThan(testCase, counts(2, 1), 0, 'camera 1 checked during the recording'); % ~5 per s, fewer on a slow computer
verifyEqual(testCase, gui.retr('capture_missing_frames'), [0 0], 'no missing frames');
end

function test_stereo_abort_while_saving(testCase)
% Abort while the images are saved: saving stops, both cameras keep the same number of image pairs (whole
% blocks of 50 pairs), nothing is loaded
folder = new_folder(testCase, 'abort_saving');
h = start_capture_gui(folder, 2, 2);
set(h.ac_pivcapture_save, 'Value', 1);
set(h.ac_imgamount, 'String', '160'); % 4 s at 80 fps
setappdata(0, 'stereo_capture_test', fullfile(folder, 'cam1', 'PIVlab_0000_A.tif'));
t = timer('ObjectVisibility', 'off', 'ExecutionMode', 'fixedSpacing', 'Period', 0.05, 'TimerFcn', @abort_when_saving, 'StopFcn', @delete_timer);
start(t);
output = evalc('acquisition.piv_capture_Callback');
if isvalid(t)
    stop(t);
end
n1 = numel(dir(fullfile(folder, 'cam1', 'PIVlab_*_A.tif')));
n2 = numel(dir(fullfile(folder, 'cam2', 'PIVlab_*_A.tif')));
verifyTrue(testCase, contains(output, sprintf('Saving aborted: %d of 160 image pairs were saved', n1)), output);
verifyEqual(testCase, n2, n1, 'same number of pairs in both cameras');
verifyLessThan(testCase, n1, 160, 'saving stopped');
verifyEqual(testCase, mod(n1, 50), 0, 'whole blocks');
verifyEqual(testCase, numel(dir(fullfile(folder, 'cam2', 'PIVlab_*_B.tif'))), n1, 'A and B files');
verifyFalse(testCase, isfile(fullfile(folder, 'PIVlab_Capture_Session.mat')), 'nothing loaded, no session');
end

function abort_when_saving(t, ~)
% presses Abort as soon as the first file is written
if isfile(getappdata(0, 'stereo_capture_test'))
    gui.put('cancel_capture', 1);
    stop(t);
end
end

function test_stereo_piv_preview(testCase)
% PIV preview (save unticked) with two full-size cameras: both shown, downsampled, frames discarded, no files
folder = new_folder(testCase, 'preview');
h = start_capture_gui(folder, 2, 2);
gui.put('ac_ROI_general', [1 1 1936 1216]);
set(h.ac_pivcapture_save, 'Value', 0);
run_with_check(@check_preview, 2);
acquisition.piv_capture_Callback;
r = getappdata(0, 'stereo_capture_test');
verifyEqual(testCase, r.n_images, 2);
verifyEqual(testCase, r.cdata_size, [608 968; 608 968], 'downsampled to <= 1280 px per camera');
verifyEqual(testCase, r.extent, [1 1936; 1 1936] + [0 0; 1 1] * (1936 + round(0.03 * 1936)), 'AbsTol', 1, 'axes in camera pixels (displayed pixels at their centres)');
verifyLessThan(testCase, r.available, 60, 'PIV preview: frames are discarded');
verifyGreaterThan(testCase, r.acquired, 30, 'cameras ran');
verifyEqual(testCase, get(h.ac_realtime_PIV, 'Value'), 0, 'no displacement view in stereo mode');
verifyFalse(testCase, isfolder(fullfile(folder, 'cam1')) && isfile(fullfile(folder, 'cam1', 'PIVlab_0000_A.tif')), 'no files in PIV preview');
end

function check_preview(~, ~)
r = struct();
ax = gui.retr('pivlab_axis');
imgs = findobj(ax, 'Type', 'image');
% wait for the first frames: opening and starting two cameras takes a few seconds before the capture loop
% draws its first frames (until then, the image area shows the empty camera images in full size)
drawn = arrayfun(@(img) double(getappdata(img, 'frames_drawn')), imgs, 'UniformOutput', false);
ready = numel(imgs) == 2 && all(cellfun(@(n) ~isempty(n) && n >= 2, drawn));
tries = getappdata(0, 'stereo_capture_test_tries');
if isempty(tries)
    tries = 0;
end
if ~ready && tries < 40
    setappdata(0, 'stereo_capture_test_tries', tries + 1);
    run_with_check(@check_preview, 0.3);
    return
end
if isappdata(0, 'stereo_capture_test_tries')
    rmappdata(0, 'stereo_capture_test_tries');
end
r.n_images = numel(imgs);
cams = zeros(1, numel(imgs));
for i = 1:numel(imgs)
    cams(i) = getappdata(imgs(i), 'camera');
end
[~, order] = sort(cams);
imgs = imgs(order);
for k = 1:numel(imgs)
    r.cdata_size(k, :) = size(imgs(k).CData);
    r.extent(k, :) = imgs(k).XData;
end
vid = imaqfind('Tag', 'OPTOcam_cam1');
r.available = vid{1}.FramesAvailable;
r.acquired = vid{1}.FramesAcquired;
setappdata(0, 'stereo_capture_test', r);
gui.put('cancel_capture', 1); % Abort
end

function test_one_camera_recording(testCase)
% 2D with the new driver: images in the project folder, normal (2D) session
folder = new_folder(testCase, 'mono');
h = start_capture_gui(folder, 2, 1);
set(h.ac_pivcapture_save, 'Value', 1);
set(h.ac_imgamount, 'String', '5');
acquisition.piv_capture_Callback;
A = imread(fullfile(folder, 'PIVlab_0004_A.tif'));
verifyEqual(testCase, trigger_of(A), 9);
verifyFalse(testCase, isfolder(fullfile(folder, 'cam1')), 'no camera folders in 2D');
verifyNotEqual(testCase, gui.retr('stereomode'), 1, '2D');
verifyEqual(testCase, numel(gui.retr('filepath')), 10);
verifyEqual(testCase, numel(imaqfind), 1, 'one camera opened');
end

function test_camera_plugged_in_again(testCase)
% recording, camera unplugged and plugged in again, next recording: the kept (stale) camera is opened again
folder = new_folder(testCase, 'replug');
h = start_capture_gui(folder, 1, 1);
set(h.ac_pivcapture_save, 'Value', 1);
set(h.ac_imgamount, 'String', '5');
acquisition.piv_capture_Callback;
old_vid = imaqfind('Tag', 'OPTOcam_cam1');
old_vid = [old_vid{:}];
src = old_vid.Source;
src.connected = false; % unplugged and plugged in again
delete(fullfile(folder, '*.tif'));
acquisition.piv_capture_Callback;
verifyTrue(testCase, isfile(fullfile(folder, 'PIVlab_0004_A.tif')), 'second recording saved');
verifyFalse(testCase, isvalid(old_vid), 'stale camera released');
verifyEqual(testCase, numel(imaqfind), 1, 'one camera opened');
end

function test_swap_cameras(testCase)
% OPTOcam settings window: serial numbers of camera 1 / 2, "Swap cameras" changes the order of the next start
folder = new_folder(testCase, 'swap');
start_capture_gui(folder, 2, 2);
gui.set_camera_setting('OPTOcam_stereo_serials', {'40000001', '40000002'});
PIVlab_capture_OPTOcam_settings_GUI;
fh = findobj('tag', 'OPTOcam_control_window');
verifyEqual(testCase, get(findobj(fh, 'tag', 'stereo_cam1_txt'), 'String'), 'Camera 1: serial nr. 40000001');
btn = findobj(fh, 'tag', 'swap_btn');
callback = get(btn, 'Callback');
callback(btn, []);
verifyEqual(testCase, gui.camera_setting('OPTOcam_stereo_serials'), {'40000002', '40000001'});
verifyEqual(testCase, get(findobj(fh, 'tag', 'stereo_cam1_txt'), 'String'), 'Camera 1: serial nr. 40000002');
close(fh);
[vids, err] = PIVlab_capture_OPTOcam_open(8, 2);
verifyEqual(testCase, err, 0);
src = vids{1}.Source;
verifyEqual(testCase, src.DeviceSerialNumber, '40000002', 'camera 1 after the swap');
end

%% helpers
function test_roi_unticks_overlays(testCase)
% ROI selection (one camera): Sharpness, Grid, Calibration and Displacement are unticked while the ROI is
% drawn and stay unticked afterwards
folder = new_folder(testCase, 'roi');
h = start_capture_gui(folder, 1, 1);
boxes = [h.ac_displ_sharp h.ac_displ_grid h.calib_dolivedetect h.ac_realtime_PIV];
set(boxes, 'Value', 1);
acquisition.display_cam_overlay_Callback(h.ac_displ_sharp);
acquisition.display_cam_overlay_Callback(h.ac_displ_grid);
preproc.cam_live_detect_Callback(h.calib_dolivedetect);
run_with_check(@check_roi, 2);
acquisition.calibROI_Callback;
r = getappdata(0, 'stereo_capture_test');
verifyEqual(testCase, r.doing_roi, 1, 'the check ran during the ROI selection');
verifyEqual(testCase, r.values, [0 0 0 0], 'overlays unticked during the ROI selection');
verifyEqual(testCase, r.appdata, [0 0 0], 'the capture code reads the unticked state');
values = zeros(1, numel(boxes));
for k = 1:numel(boxes)
    values(k) = get(boxes(k), 'Value');
end
verifyEqual(testCase, values, [0 0 0 0], 'still unticked after the ROI selection');
end

function check_roi(~, ~)
% runs while calibROI_Callback waits for the double click on the ROI: read the checkboxes, then apply the ROI
h = gui.gethand;
r.doing_roi = gui.retr('doing_roi');
r.values = [get(h.ac_displ_sharp, 'Value') get(h.ac_displ_grid, 'Value') get(h.calib_dolivedetect, 'Value') get(h.ac_realtime_PIV, 'Value')];
r.appdata = [gui.retr('sharpness_enabled') gui.retr('crosshair_enabled') gui.retr('do_charuco_detection')];
setappdata(0, 'stereo_capture_test', r);
uiresume; % = double click on the ROI
end

function test_model_kept_for_session(testCase)
% The OPTOcam model is detected once per session: opening "Acquire images" again does not look for the cameras
% again; selecting the entry in the menu does. "No OPTOcam found" is not kept.
folder = new_folder(testCase, 'session_model');
h = start_capture_gui(folder, 1, 1);
verifyFalse(testCase, logical(gui.retr('OPTOcam_missing')), 'OPTOcam 2/80 detected');
mock_imaq_setup(0, 80); % camera unplugged: looking for it again would find no OPTOcam
acquisition.capture_images_Callback; % "Acquire images" again
verifyFalse(testCase, logical(gui.retr('OPTOcam_missing')), 'the model of this session is used again');
verifyEqual(testCase, gui.retr('camera_type'), 'OPTOcam');
acquisition.select_capture_config_Callback(h.ac_config); % entry selected in the menu
verifyTrue(testCase, logical(gui.retr('OPTOcam_missing')), 'selected in the menu: detected again, no OPTOcam');
mock_imaq_setup(1, 80); % plugged in again
acquisition.capture_images_Callback;
verifyFalse(testCase, logical(gui.retr('OPTOcam_missing')), '"none" is not kept: found when "Acquire images" is opened again');
end

function folder = new_folder(testCase, name)
folder = fullfile(testCase.TestData.Dir, name);
mkdir(folder);
end

function h = start_capture_gui(folder, n_connected, n_cameras)
% PIVlab with the OPTOcam 2/80 configuration, simulated cameras at 80 frames/s, ROI 320 x 240
mock_imaq_setup(n_connected, 80);
helper_start_pivlab();
h = gui.gethand;
set(h.ac_project, 'String', folder);
set(h.ac_config, 'Value', find(strcmp(h.ac_config.String, 'PIVlab LD-PS + OPTOcam'))); % the simulated cameras are detected as OPTOcam 2/80
acquisition.select_capture_config_Callback(h.ac_config); % selected in the menu: the model is detected again
set(h.ac_fps, 'Value', find(strcmp(h.ac_fps.String, '80')));
gui.put('ac_ROI_general', [1 1 320 240]);
set(h.ac_stereo, 'Value', double(n_cameras == 2));
gui.set_camera_setting('OPTOcam_stereo_serials', []);
end

function run_with_check(check_function, delay)
% hidden timer (control_simple_sync_serial deletes the visible ones): check_function runs once after delay seconds
setappdata(0, 'stereo_capture_test', []);
t = timer('ObjectVisibility', 'off', 'StartDelay', delay, 'TimerFcn', check_function, 'StopFcn', @delete_timer);
start(t);
end

function delete_timer(t, ~)
delete(t);
end

function n = trigger_of(frame)
n = double(frame(1, 1)) + 256 * double(frame(1, 2));
end
