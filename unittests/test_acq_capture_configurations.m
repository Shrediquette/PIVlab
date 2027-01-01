function tests = test_acq_capture_configurations
%TEST_ACQ_CAPTURE_CONFIGURATIONS The menu "Select configuration" (acquisition.capture_configurations): its texts
%   are only displayed. All tests use a menu with other texts. Simulated cameras, no hardware. The controls of
%   PIVlab are in a figure that is never shown.
%   Run with: results = runtests('unittests/test_acq_capture_configurations.m')
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
helper_setup_once(testCase);
testCase.TestData.Mocks = fullfile(testCase.TestData.Root, 'unittests', 'mocks_imaq');
testCase.TestData.WebcamMocks = fullfile(testCase.TestData.Root, 'unittests', 'mocks_webcam');
addpath(genpath(fullfile(testCase.TestData.Root, 'PIVlab_capture_resources', 'OPTOcam')));
addpath(testCase.TestData.Mocks, testCase.TestData.WebcamMocks);
mock_imaq_setup(1, 80);
testCase.TestData.OldFolder = cd(testCase.TestData.Root); % the icons are loaded from here
end

function teardownOnce(testCase)
cd(testCase.TestData.OldFolder);
imaqreset();
rmpath(testCase.TestData.Mocks, testCase.TestData.WebcamMocks);
helper_teardown_once(testCase);
end

function setup(~)
fig = figure('Visible', 'off', 'Tag', 'hgui', 'Units', 'characters', 'Position', [0 0 240 60]);
setappdata(0, 'hgui', fig);
guidata(fig, guihandles(fig));
start_values = {'panelwidth', 50; 'margin', 1.5; 'panelheighttools', 13; 'panelheightpanels', 45; ...
    'quickwidth', 50; 'quickheight', 3.5; 'quickvisible', 1; 'darkmode', 0; 'batchModeActive', 1; 'toggler', 0};
for k = 1:size(start_values, 1)
    gui.put(start_values{k, 1}, start_values{k, 2});
end
gui.generateUI;
gui.generateMenu;
gui.put('pivlab_axis', axes('Units', 'characters', 'Parent', fig));
handles = gui.gethand;
for k = 1:numel(handles.ac_config.String)
    handles.ac_config.String{k} = ['Renamed entry ' int2str(k)];
end
end

function teardown(~)
delete(getappdata(0, 'hgui'));
rmappdata(0, 'hgui');
end

function test_fixed_names(testCase)
% the names are stored in sessions: they must not change. New entries can be added.
configurations = acquisition.capture_configurations;
stored_names = {'webcam', 'diode_optocam', 'diode_pco_edge26', 'diode_pco_panda', 'diode_pco_pixelfly', ...
    'diode_optronis', 'diode_chronos', 'diode_basler', 'diode_flir'};
testCase.verifyEmpty(setdiff(stored_names, {configurations.name}));
testCase.verifyEqual(numel(unique({configurations.name})), numel(configurations), 'a name exists twice');
testCase.verifyEqual(numel(unique({configurations.text})), numel(configurations), 'a text exists twice');
end

function test_settings_of_every_entry(testCase)
% camera type, sensor size and smallest pulse distance belong to the selected entry, whatever the menu shows
expected = {'webcam', 'webcam', [640 480], 1000; 'diode_pco_edge26', 'pco_edge26', [5120 5120], 5; ...
    'diode_pco_panda', 'pco_panda', [5120 5120], 10; 'diode_pco_pixelfly', 'pco_pixelfly', [1392 1040], 10; ...
    'diode_optronis', 'OPTRONIS', [1280 860], 20; 'diode_chronos', 'chronos', [1280 1024], 20; ...
    'diode_basler', 'basler', [2048 1088], 150; 'diode_flir', 'flir', [1440 1080], 470};
gui.put('camera_sub_type', 'Cyclone-1HS-3500-M');
handles = gui.gethand;
for k = 1:size(expected, 1)
    helper_select_configuration(expected{k, 1});
    acquisition.select_capture_config_Callback;
    testCase.verifyEqual(gui.retr('camera_type'), expected{k, 2});
    testCase.verifyEqual(gui.retr('max_cam_res'), expected{k, 3}, expected{k, 1});
    testCase.verifyEqual(gui.retr('min_allowed_interframe'), expected{k, 4}, expected{k, 1});
    testCase.verifyEqual(strcmp(handles.ac_connect.Enable, 'on'), ~strcmp(expected{k, 1}, 'webcam'), 'synchronizer');
end
% every entry of the menu is tested (the OPTOcam below)
configurations = acquisition.capture_configurations;
testCase.verifyEmpty(setdiff({configurations.name}, [expected(:, 1)' {'diode_optocam'}]), 'new entry: add it here');
end

function test_optocam_models(testCase)
models = {'2_80', 'OPTOcam'; '2_80_v2', 'OPTOcam_2_80_v2'; '20_9', 'OPTOcam_20_9'};
helper_select_configuration('diode_optocam');
for k = 1:size(models, 1)
    gui.put('OPTOcam_detected_models', models(k, 1));
    acquisition.select_capture_config_Callback;
    testCase.verifyEqual(gui.retr('camera_type'), models{k, 2});
    testCase.verifyFalse(PIVlab_capture_OPTOcam_missing);
end
gui.put('OPTOcam_detected_models', {});
acquisition.select_capture_config_Callback;
testCase.verifyEqual(gui.retr('camera_type'), 'OPTOcam', 'no OPTOcam: the laser works with the 2/80 timing');
testCase.verifyTrue(PIVlab_capture_OPTOcam_missing);
end

function test_saved_selection(testCase)
% sessions and the last acquisition settings store the name: found again although the text was changed
handles = gui.gethand;
helper_select_configuration('diode_chronos');
selected = handles.ac_config.Value;
saved = gui.collect_settings;
testCase.verifyEqual(saved.popup_texts.ac_config, 'diode_chronos');
handles.ac_config.Value = 1;
handles.ac_config.String{selected} = 'Renamed again';
notes = gui.apply_settings(saved, {'acquisition'}, true);
testCase.verifyEqual(handles.ac_config.Value, selected);
testCase.verifyEmpty(notes);
end

function test_roi_preset(testCase)
% the context menu of the ROI passes the size
gui.put('doing_roi', 1);
gui.put('max_cam_res', [5120 5120]);
gui.put('camera_type', 'pco_panda');
ax = gui.retr('pivlab_axis');
image(zeros(5120, 5120), 'Parent', ax);
ax.XLim = [0.5 5120.5];
ax.YLim = [0.5 5120.5];
rect = images.roi.Rectangle(ax, 'Position', [1 1 100 100], 'Tag', 'new_ROImethod');
roi.setdefaultroi([], [], [1200 896]);
testCase.verifyEqual(rect.Position, [1961 2113 1200 896]);
end
