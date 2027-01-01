function tests = test_acq_camera_bits
%TEST_ACQ_CAMERA_BITS Bit depth of the selected camera (acquisition.camera_bits): it is written into the
%   acquisition log and used for the timing of the oltSync. No hardware, no PIVlab window (an invisible
%   figure holds the camera settings).
%   Run with: results = runtests('unittests/test_acq_camera_bits.m')
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
helper_setup_once(testCase);
addpath(genpath(fullfile(testCase.TestData.Root, 'PIVlab_capture_resources', 'oltSync')));
end

function teardownOnce(testCase)
helper_teardown_once(testCase);
end

function setup(testCase)
testCase.TestData.Figure = figure('Visible', 'off');
setappdata(0, 'hgui', testCase.TestData.Figure);
end

function teardown(testCase)
delete(testCase.TestData.Figure);
rmappdata(0, 'hgui');
end

function test_every_camera_has_its_own_setting(testCase)
% all settings are different from each other: a mixed up camera is found
gui.set_camera_setting('OPTOcam_bits', 12);
gui.set_camera_setting('OPTOcam_20_9_bits', 9);
gui.set_camera_setting('OPTOcam_2_80_v2_bits', 11);
gui.set_camera_setting('OPTRONIS_bits', 10);
gui.set_camera_setting('Chronos_bits', 14);
testCase.verifyEqual(acquisition.camera_bits('OPTOcam'), 12, 'OPTOcam 2/80');
testCase.verifyEqual(acquisition.camera_bits('OPTOcam_20_9'), 9, 'OPTOcam 20/9');
testCase.verifyEqual(acquisition.camera_bits('OPTOcam_2_80_v2'), 11, 'OPTOcam 2/80 v2');
testCase.verifyEqual(acquisition.camera_bits('OPTRONIS'), 10, 'OPTRONIS');
testCase.verifyEqual(acquisition.camera_bits('chronos'), 14, 'Chronos');
testCase.verifyEqual(acquisition.camera_bits('basler'), 8, 'Basler');
testCase.verifyEqual(acquisition.camera_bits('flir'), 8, 'FLIR');
testCase.verifyEqual(acquisition.camera_bits('pco_panda'), 16, 'pco: 16 bit files');
end

function test_nothing_set(testCase)
testCase.verifyEqual(acquisition.camera_bits('OPTOcam'), 8);
testCase.verifyEqual(acquisition.camera_bits('OPTRONIS'), 8);
testCase.verifyEqual(acquisition.camera_bits('chronos'), 12, 'default of the Chronos setup window');
end

function test_every_camera_of_the_menu_is_known(testCase)
% a new camera needs its own case in acquisition.camera_bits
code = fileread(fullfile(testCase.TestData.Root, '+acquisition', 'select_capture_config_Callback.m'));
found = regexp(code, 'gui\.put\(''camera_type'',''(\w+)''\)', 'tokens');
testCase.assertGreaterThan(numel(found), 8, 'the cameras were not found in the file');
for k = 1:numel(found)
    camera_type = found{k}{1};
    bits = acquisition.camera_bits(camera_type);
    testCase.verifyTrue(isscalar(bits) && bits >= 8, camera_type);
end
verifyError(testCase, @() acquisition.camera_bits('unknown_camera'), 'PIVlab:unknownCamera');
end

function test_timing_of_the_cyclone_after_an_optocam_with_12_bit(testCase)
% the OPTOcam 2/80 was set to 12 bit earlier: the timing of the Cyclone-2-2000 knows only 8 and 10 bit
gui.set_camera_setting('OPTOcam_bits', 12);
gui.set_camera_setting('OPTRONIS_bits', 10);
bits = acquisition.camera_bits('OPTRONIS');
[~, pin_string] = PIVlab_calc_oltsync_timings('OPTRONIS', 'Cyclone-2-2000-M', bits, 1000, 350, 200, 50);
testCase.verifyNotEmpty(pin_string);
end
