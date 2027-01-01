function tests = test_acq_camera_blind_time
%TEST_ACQ_CAMERA_BLIND_TIME Blind time of every camera (acquisition.camera_blind_time). The values control the real
%   laser and camera timing of the oltSync: they must only change after a measurement. The timing graph (xmSync or
%   no synchronizer) uses the same values. No hardware, the controls of PIVlab are in a figure that is never shown.
%   Run with: results = runtests('unittests/test_acq_camera_blind_time.m')
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
helper_setup_once(testCase);
resources = fullfile(testCase.TestData.Root, 'PIVlab_capture_resources');
addpath(genpath(fullfile(resources, 'OPTOcam')), fullfile(resources, 'oltSync'));
end

function teardownOnce(testCase)
helper_teardown_once(testCase);
end

function test_values_of_the_hardware(testCase)
% camera, type, bit depth, blind time in us, signals for 100 images/s, pulse distance 500 us, 50 % energy
expected = { ...
    'OPTOcam', '', 8, 44; ...
    'OPTOcam', '', 12, 96; ...
    'OPTOcam_2_80_v2', '', 8, 107; ...
    'OPTOcam_2_80_v2', '', 12, 133; ...
    'OPTOcam_20_9', '', 8, 2; ...
    'OPTOcam_20_9', '', 12, 2; ...
    'pco_pixelfly', '', 16, 2; ...
    'pco_panda', '', 16, 2; ...
    'pco_edge26', '', 16, 2; ...
    'chronos', '', 12, 8; ...
    'basler', '', 8, 130; ...
    'flir', '', 8, 425; ...
    'OPTRONIS', 'Cyclone-2-2000-M', 8, 8; ...
    'OPTRONIS', 'Cyclone-2-2000-M', 10, 8; ...
    'OPTRONIS', 'Cyclone-2-2000-M-bitflow', 10, 8; ...
    'OPTRONIS', 'Cyclone-1HS-3500-M', 8, 3; ...
    'OPTRONIS', 'Cyclone-25-150-M', 8, 27; ...
    'OPTRONIS', 'Cyclone-25-150-M-bitflow', 10, 27; ...
    'OPTRONIS', 'CyclonePlus-25-M', 8, 27; ...
    'OPTRONIS', 'CyclonePlus-25-M-bitflow', 8, 27};
for k = 1:size(expected, 1)
    name = [expected{k, 1} ' ' expected{k, 2} ' ' int2str(expected{k, 3}) ' bit'];
    blind_time = acquisition.camera_blind_time(expected{k, 1}, expected{k, 2}, expected{k, 3});
    testCase.verifyEqual(blind_time, expected{k, 4}, name);
    % the oltSync gets the same value: camera signal = period - blind time (cameras with one image per trigger)
    timing = PIVlab_calc_oltsync_timings(expected{k, 1}, expected{k, 2}, expected{k, 3}, 100, 350, 500, 50);
    if ~any(strcmp(expected{k, 1}, {'OPTOcam_20_9', 'pco_pixelfly', 'pco_panda', 'pco_edge26'}))
        testCase.verifyEqual(timing{1, 2}, 10000 - expected{k, 4}, [name ': signal of the camera']);
    elseif ~strcmp(expected{k, 1}, 'OPTOcam_20_9')
        testCase.verifyEqual(timing{2, 2} - timing{2, 1}, 250 - expected{k, 4}, [name ': laser pulse']);
    end
end
end

function test_signals_of_the_oltsync(testCase)
% complete signals that are sent to the oltSync (100 images/s, pulse distance 500 us, energy 50 %)
[~, pins] = PIVlab_calc_oltsync_timings('OPTRONIS', 'Cyclone-2-2000-M', 8, 100, 350, 500, 50);
testCase.verifyEqual(pins, '0,9992,10000,19992:9628,9870,10128,10370');
[~, pins] = PIVlab_calc_oltsync_timings('pco_panda', '', 16, 10, 350, 500, 50);
testCase.verifyEqual(pins, '0,353:4,252,504,752');
end

function test_every_camera_of_the_menu_is_known(testCase)
configurations = acquisition.capture_configurations;
camera_types = [setdiff({configurations.camera}, {'OPTOcam_detect'}), {'OPTOcam', 'OPTOcam_20_9', 'OPTOcam_2_80_v2'}];
for k = 1:numel(camera_types)
    testCase.verifyGreaterThan(acquisition.camera_blind_time(camera_types{k}, '', []), 0, camera_types{k});
end
testCase.verifyError(@() acquisition.camera_blind_time('unknown_camera', '', 8), 'PIVlab:unknownCamera');
end

function test_graph_uses_the_same_value(testCase)
% xmSync and no synchronizer: the exposure in the graph ends one blind time before the next one starts
fig = figure('Visible', 'off');
setappdata(0, 'hgui', fig);
testCase.addTeardown(@close_figures, fig);
uicontrol(fig, 'Style', 'popupmenu', 'Tag', 'ac_fps', 'String', {'100'});
uicontrol(fig, 'Style', 'checkbox', 'Tag', 'ac_enable_straddling_figure', 'Value', 1);
uicontrol(fig, 'Style', 'edit', 'Tag', 'ac_interpuls', 'String', '500');
uicontrol(fig, 'Style', 'edit', 'Tag', 'ac_power', 'String', '50');
guidata(fig, guihandles(fig));
gui.put('camera_type', 'OPTRONIS');
gui.put('camera_sub_type', 'Cyclone-2-2000-M');
sync_types = {'xmSync', []};
for k = 1:2
    gui.put('sync_type', sync_types{k});
    acquisition.initiate_straddling_graph;
    graph = findobj('Tag', 'straddling_figure');
    exposure = findobj(graph, 'Type', 'line', 'DisplayName', 'Camera Exposure');
    testCase.verifyEqual(exposure.XData(3), 10000 - 8, 'end of the first exposure');
end
end

function close_figures(fig)
delete(findobj('Tag', 'straddling_figure'));
delete(fig);
if isappdata(0, 'hgui')
    rmappdata(0, 'hgui');
end
end
