%% Tests of the automatic OPTOcam detection (2/80, 2/80 v2 or 20/9), no hardware, no GUI
%
% PIVlab_capture_OPTOcam_model tells the models apart by their model name (DeviceModelName), which is only
% known after opening the camera. PIVlab_capture_OPTOcam_detect lists the connected models
% (simulated cameras: unittests/mocks_imaq).
%
% Run with:
%   runtests('unittests/test_acq_optocam_detect.m')

function tests = test_acq_optocam_detect
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
root = helper_root();
addpath(root);
addpath(fullfile(root, 'PIVlab_capture_resources', 'OPTOcam'));
testCase.TestData.Mocks = fullfile(root, 'unittests', 'mocks_imaq');
addpath(testCase.TestData.Mocks); % in front of the Image Acquisition Toolbox
end

function teardownOnce(testCase)
imaqreset(); % the simulated cameras (still on the path)
rmpath(testCase.TestData.Mocks);
end

% -------------------------------------------------------------------------

function test_model_from_model_name(testCase)
verifyEqual(testCase, PIVlab_capture_OPTOcam_model('BF3-5M-0204AG'), '20_9');
verifyEqual(testCase, PIVlab_capture_OPTOcam_model('BF3-5M-0024BG'), '2_80_v2');
verifyEqual(testCase, PIVlab_capture_OPTOcam_model('daA1920-160um'), '2_80');
verifyEqual(testCase, PIVlab_capture_OPTOcam_model(' daA1920-160um '), '2_80', 'spaces around the name');
verifyEqual(testCase, PIVlab_capture_OPTOcam_model("BF3-5M-0204AG"), '20_9', 'string');
verifyEqual(testCase, PIVlab_capture_OPTOcam_model('daA1920-160uc'), '', 'color version');
verifyEqual(testCase, PIVlab_capture_OPTOcam_model('a2A1920-160umBAS'), '', 'the whole name has to match');
verifyEqual(testCase, PIVlab_capture_OPTOcam_model('acA1920-155um'), '');
verifyEqual(testCase, PIVlab_capture_OPTOcam_model('BF3-5M-0204'), '');
verifyEqual(testCase, PIVlab_capture_OPTOcam_model(''), '');
verifyEqual(testCase, PIVlab_capture_OPTOcam_model([]), '');
end

function test_detect_connected_models(testCase)
set_devices({}, {});
verifyEqual(testCase, detect(), {});
set_devices({'Camera (40000001)'}, {'daA1920-160um'});
verifyEqual(testCase, detect(), {'2_80'});
set_devices({'Camera (40000001)', 'Camera (40000002)'}, {'daA1920-160um', 'daA1920-160um'});
verifyEqual(testCase, detect(), {'2_80'}, 'stereo: two 2/80 are one model');
set_devices({'Camera (40000001)'}, {''});
verifyEqual(testCase, detect(), {}, 'model name not readable');
set_devices({'MATRIX VISION GmbH VID164C_PID5533_FF000001'}, {'BF3-5M-0204AG'});
verifyEqual(testCase, detect(), {'20_9'});
set_devices({'MATRIX VISION GmbH VID164C_PID5533_FF000002'}, {'BF3-5M-0024BG'});
verifyEqual(testCase, detect(), {'2_80_v2'}, 'same vendor and product ID as the 20/9');
set_devices({'MATRIX VISION GmbH VID164C_PID5533_FF000001', 'OPTOcam 2/80', 'MATRIX VISION GmbH VID164C_PID5533_FF000002', 'Camera (2161)'}, ...
    {'BF3-5M-0204AG', 'daA1920-160um', 'BF3-5M-0024BG', 'acA2000-165um'});
verifyEqual(testCase, detect(), {'20_9', '2_80', '2_80_v2'}, 'all three models, other cameras ignored');
verifyEmpty(testCase, imaqfind, 'all cameras are closed again');
end

function test_model_name_of_an_open_camera(testCase)
% a camera that PIVlab keeps open is not opened a second time
set_devices({'Camera (40000001)'}, {'daA1920-160um'});
vid = videoinput('gentl', 1, 'Mono8');
verifyEqual(testCase, PIVlab_capture_OPTOcam_model_name('gentl', 1), 'daA1920-160um');
verifyNumElements(testCase, imaqfind, 1, 'no second videoinput');
delete(vid);
verifyEqual(testCase, PIVlab_capture_OPTOcam_model_name('gentl', 1), 'daA1920-160um');
verifyEmpty(testCase, imaqfind, 'the briefly opened camera is closed again');
end

function test_likely_cameras_first(testCase)
% Balluff cameras (vendor ID VID164C in the device name) first for the 20/9 and 2/80 v2, last for the 2/80;
% no camera is left out
info = struct('DeviceName', {'OPTOcam 2/80', 'MATRIX VISION GmbH VID164C_PID5533_FF000001', 'Camera (2161)', 'x vid164c y'});
verifyEqual(testCase, PIVlab_capture_OPTOcam_candidates(info, '20_9'), [2 4 1 3]);
verifyEqual(testCase, PIVlab_capture_OPTOcam_candidates(info, '2_80_v2'), [2 4 1 3]);
verifyEqual(testCase, PIVlab_capture_OPTOcam_candidates(info, '2_80'), [1 3 2 4]);
verifyEmpty(testCase, PIVlab_capture_OPTOcam_candidates(struct('DeviceName', {}), '2_80'));
end

% -------------------------------------------------------------------------

function models = detect()
[models, imaq_error] = PIVlab_capture_OPTOcam_detect();
assert(imaq_error == 0);
end

function set_devices(names, model_names)
mock_imaq_setup(0, 80);
reg = getappdata(0, 'mock_imaq');
reg.devices = struct('name', names, 'serial', repmat({'1'}, size(names)), 'model', model_names);
setappdata(0, 'mock_imaq', reg);
end
