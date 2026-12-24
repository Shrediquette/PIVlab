function tests = test_gui_turbulence
%TEST_GUI_TURBULENCE PIVlab window: the panel "Turbulence statistics" (STDEV, TKE, Reynolds shear stress,
%   turbulence intensity): calculation, display, calibration, extraction, exports, sessions, and that
%   frames which are already mean velocities are never used in a calculation.
%   A known flow with sinusoidal fluctuations replaces the result of a quick analysis of noise images:
%   u' = A cos(p), v' = B cos(p + phi) (px per frame, v downward) in 6 frames of one period, so that
%   u'u' = A^2/2 * 6/5, v'v' = B^2/2 * 6/5, u'v' = A B cos(phi)/2 * 6/5.
%   All quantities, axis settings and stereo-PIV without the window: test_truth_turbulence.
%   Run with: run_pivlab_tests('test_gui_turbulence')
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
helper_setup_once(testCase);
addpath(fullfile(testCase.TestData.Root, 'unittests', 'parity', 'mocks'), '-begin');   % uiputfile
sz = helper_gui_noise_session(testCase.TestData.Dir, 6);
h = gui.gethand;
set(h.colorbarpos, 'Value', find(strcmp(get(h.colorbarpos, 'String'), 'EastOutside')));
testCase.TestData.size = sz;
testCase.TestData.Analyzed = gui.retr('resultslist');
end

function teardownOnce(testCase)
rmpath(fullfile(testCase.TestData.Root, 'unittests', 'parity', 'mocks'));
setappdata(0, 'parity_mock_file', []);
helper_teardown_once(testCase);
end

function test_panel_and_menu(testCase)
h = gui.gethand;
hgui = getappdata(0, 'hgui');
known_flow(testCase);
item = findall(hgui, 'Tag', 'menu_turbulence');
feval(get(item, 'Callback'), item, []);
testCase.verifyEqual(char(h.multip33.Visible), 'on');
testCase.verifyEmpty(findall(h.multip22, 'String', 'Calculate stdev'));
testCase.verifyEmpty(findall(h.multip22, 'String', 'Calculate TKE'));
% nothing calculated yet: message instead of an empty display
setappdata(0, 'PIVlabTestLastMessage', []);
set(h.turbulence_show, 'Value', 2);
plot.turbulence_show_Callback([], [], []);
message = getappdata(0, 'PIVlabTestLastMessage');
testCase.verifyEqual(message.title, 'No turbulence statistics');
testCase.verifyEqual(get(h.turbulence_show, 'Value'), 1);
% Basic mode hides menu entry and panel
gui.apply_ui_mode('basic');
testCase.verifyEqual(char(get(item, 'Visible')), 'off');
testCase.verifyEqual(char(h.multip33.Visible), 'off');
gui.apply_ui_mode('advanced');
testCase.verifyEqual(char(get(item, 'Visible')), 'on');
end

function test_calculate_and_show(testCase)
h = gui.gethand;
T = known_flow(testCase);
plot.turbulence_Callback([], [], []);
calculate('1:end');
rl = gui.retr('resultslist');
filename = gui.retr('filename');
testCase.verifyEqual(size(rl, 2), 7);
testCase.verifyEqual(filename(13:14), {'TURBULENCE of frames 1:6'; 'TURBULENCE of frames 1:6'});
testCase.verifyEqual(gui.retr('ismean'), [0; 0; 0; 0; 0; 0; 1]);
testCase.verifyEqual(get(h.fileselector, 'Value'), 7, 'the new frame is shown');
testCase.verifyEqual(gui.retr('displaywhat'), 15, 'TKE is shown first');
% vectors = mean velocity
helper_truth_verify(testCase, rl{3, 7}, T.u, 1e-9, 'mean u');
helper_truth_verify(testCase, rl{4, 7}, T.v, 1e-9, 'mean v');
% every quantity, for every calibration, without calculating again
C = helper_truth_cases('short');
for k = 1:numel(C)
    c = C(k);
    helper_gui_calibration(c, testCase.TestData.size);
    plot.turbulence_Callback([], [], []);
    items = get(h.turbulence_show, 'String');
    testCase.verifyEqual(numel(items), 6, 'vectors only + 5 quantities in 2D');
    E = expected(T, c);
    for i = 2:numel(items)
        set(h.turbulence_show, 'Value', i);
        plot.turbulence_show_Callback([], [], []);
        [map, id] = shown_map(7);
        helper_truth_verify(testCase, map, E{id - 14}, 1e-9, [c.name ': ' items{i}]);
        testCase.verifyEqual(colour_bar_text(), items{i}, [c.name ': colour bar']);
        testCase.verifyTrue(endsWith(items{i}, 'in %') || contains(items{i}, char(c.units)), [c.name ': unit in ' items{i}]);
        % autoscale: the limits in both panels are those of the map
        testCase.verifyEqual(get(h.mapscale_max2, 'String'), get(h.mapscale_max, 'String'));
        testCase.verifyEqual(str2double(get(h.mapscale_max2, 'String')), max(map(:)), 'RelTol', 0.2, [c.name ': limit of ' items{i}]);
    end
end
testCase.verifyEqual(size(gui.retr('resultslist'), 2), 7, 'showing and calibrating add no frame');
end

function test_mean_frames_are_never_included(testCase)
% The appended frames are mean velocities. "1:end" must not use them, however often and in whatever order
% the buttons are clicked, and an explicit selection with such a frame is refused.
h = gui.gethand;
known_flow(testCase);
calculate('1:end');
rl = gui.retr('resultslist');
reference = rl{18, 7};
reference_u = rl{3, 7};
calculate('1:end');                                % frame 7 is a mean velocity now
set(h.selectedFramesMean, 'String', '1:end');
set(h.append_replace, 'Value', 1);
plot.temporal_operation_Callback([], [], 1);       % mean  -> frame 9
plot.temporal_operation_Callback([], [], 0);       % sum   -> frame 10
calculate('1:end');                                % frame 11
rl = gui.retr('resultslist');
filename = gui.retr('filename');
testCase.verifyEqual(size(rl, 2), 11);
testCase.verifyEqual(gui.retr('ismean'), [zeros(6, 1); ones(5, 1)]);
for frame = [8 11]
    testCase.verifyEqual(rl{18, frame}, reference, sprintf('frame %d: mean frames were used', frame));
    testCase.verifyEqual(rl{3, frame}, reference_u, sprintf('frame %d: mean velocity', frame));
    testCase.verifyEqual(filename{2 * frame}, 'TURBULENCE of frames 1:6');
end
testCase.verifyEqual(rl{3, 9}, reference_u, '"Calculate mean" with turbulence frames in the session');
testCase.verifyEqual(filename{18}, 'MEAN of frames 1:6');
testCase.verifyEqual(rl{3, 10}, 6 * reference_u, 'RelTol', 1e-12, '"Calculate sum"');
% asked for explicitly
for selection = {'1:7', '1,2,9', '7:11', '[1:3;4:8]', '1:11'}
    setappdata(0, 'PIVlabTestLastMessage', []);
    calculate(selection{1});
    message = getappdata(0, 'PIVlabTestLastMessage');
    testCase.verifyTrue(contains(message.message, 'already consist of mean vectors'), selection{1});
    testCase.verifyEqual(size(gui.retr('resultslist'), 2), 11, [selection{1} ': no frame is appended']);
    set(h.selectedFramesMean, 'String', selection{1});
    plot.temporal_operation_Callback([], [], 1);
    testCase.verifyEqual(size(gui.retr('resultslist'), 2), 11, [selection{1} ': mean']);
end
% after a session was saved and loaded
export.save_session_function(testCase.TestData.Dir, 'mean_frames.mat');
import.load_session_Callback(1, fullfile(testCase.TestData.Dir, 'mean_frames.mat')); drawnow;
calculate('1:end');
rl = gui.retr('resultslist');
testCase.verifyEqual(size(rl, 2), 12);
testCase.verifyEqual(rl{18, 12}, reference, 'loaded session');
% the command line, with the same session
r = pivlab.loadSession(fullfile(testCase.TestData.Dir, 'mean_frames.mat'));
testCase.verifyEqual(r.isMean', [false(1, 6) true(1, 5)]);
t = pivlab.turbulence(r);
testCase.verifyEqual(t.px.covariances{1}, reference, 'command line');
testCase.verifyEqual(t.frameLabels, "TURBULENCE of frames 1:6");
end

function test_analyze_after_statistics(testCase)
% ANALYZE removes the appended frames before it starts. With a video, their entries in the frame list
% stayed, so ANALYZE made an extra "real" result of them, which the next "1:end" included (found 2026-12-23).
h = gui.gethand;
known_flow(testCase);
calculate('1:end');
helper_gui_analyze();
testCase.verifyEqual(size(gui.retr('resultslist'), 2), 6);
testCase.verifyEmpty(gui.retr('derived'));
calculate('1:end');
filename = gui.retr('filename');
testCase.verifyEqual(filename{14}, 'TURBULENCE of frames 1:6');
testCase.verifyEqual(numel(filename), 14);
% the same images as a video
known_flow(testCase);
old = struct('filepath', {gui.retr('filepath')}, 'filename', {gui.retr('filename')}, 'framenum', gui.retr('framenum'), 'framepart', gui.retr('framepart'));
file = fullfile(testCase.TestData.Dir, 'noise.avi');
writer = VideoWriter(file, 'Grayscale AVI');
open(writer);
for k = 1:12
    writeVideo(writer, imread(old.filepath{k}));
end
close(writer);
gui.put('filepath', repmat({file}, 12, 1));
gui.put('filename', repmat({'noise.avi'}, 12, 1));
gui.put('video_reader_object', VideoReader(file));
gui.put('video_frame_selection', (1:12)');
gui.put('video_selection_done', 1);
set(h.algorithm_selection, 'Value', 1);
helper_gui_analyze();
testCase.verifyEqual(size(gui.retr('resultslist'), 2), 6);
calculate('1:end');
testCase.verifyEqual(numel(gui.retr('video_frame_selection')), 14);
helper_gui_analyze();
testCase.verifyEqual(numel(gui.retr('video_frame_selection')), 12, 'video frame list');
testCase.verifyEqual(size(gui.retr('resultslist'), 2), 6, 'the statistics frame became a result');
calculate('1:end');
filename = gui.retr('filename');
testCase.verifyEqual(filename{14}, 'TURBULENCE of frames 1:6');
gui.put('video_selection_done', 0);
gui.put('video_reader_object', []);
gui.put('video_frame_selection', []);
plot.remove_result_frames
gui.put('filepath', old.filepath); gui.put('filename', old.filename);
gui.put('framenum', old.framenum); gui.put('framepart', old.framepart);
end

function test_wrong_selections(testCase)
known_flow(testCase);
cases = {'3', 'at least two'; '[1:3;5]', 'at least two'; '2,2', 'at least two'; '1:20', 'exceeds'; '0:3', 'exceeds'; ...
    'abc', 'syntax'; '', 'syntax'; '1:2.5', 'syntax'};
for k = 1:size(cases, 1)
    setappdata(0, 'PIVlabTestLastMessage', []);
    calculate(cases{k, 1});
    message = getappdata(0, 'PIVlabTestLastMessage');
    testCase.verifyTrue(~isempty(message) && contains(message.message, cases{k, 2}), ['selection "' cases{k, 1} '"']);
    testCase.verifyEqual(size(gui.retr('resultslist'), 2), 6);
    testCase.verifyEmpty(gui.retr('busy_since'), 'still locked');
end
end

function test_normal_frames_show_vectors(testCase)
h = gui.gethand;
known_flow(testCase);
calculate('1:end');
set(h.fileselector, 'Value', 2); gui.fileselector_Callback();
ax = gui.retr('pivlab_axis');
testCase.verifyEmpty(findobj(ax, 'Tag', 'derivhint'), 'no hint "needs to be calculated"');
testCase.verifyEmpty(findall(getappdata(0, 'hgui'), 'Type', 'ColorBar'));
% choosing a quantity shows the frame that has it
set(h.turbulence_show, 'Value', 4); plot.turbulence_show_Callback([], [], []);
testCase.verifyEqual(get(h.fileselector, 'Value'), 7);
testCase.verifyEqual(gui.retr('displaywhat'), 17);
% vectors only
set(h.turbulence_show, 'Value', 1); plot.turbulence_show_Callback([], [], []);
testCase.verifyEmpty(findall(getappdata(0, 'hgui'), 'Type', 'ColorBar'));
% a parameter of the panel "Derive Parameters" replaces the turbulence map; the panel shows that
set(h.turbulence_show, 'Value', 2); plot.turbulence_show_Callback([], [], []);
plot.derivs_Callback([], [], []);
set(h.derivchoice, 'Value', 2); plot.apply_deriv_all_Callback([], [], []);
testCase.verifyEqual(gui.retr('displaywhat'), 2);
testCase.verifyTrue(startsWith(colour_bar_text(), 'Vorticity'));
plot.turbulence_Callback([], [], []);
testCase.verifyEqual(get(h.turbulence_show, 'Value'), 1);
set(h.derivchoice, 'Value', 1);
end

function test_removed_frames_leave_nothing_behind(testCase)
% the colour map of a removed frame was shown for the next appended frame (found 2026-12-23)
h = gui.gethand;
known_flow(testCase);
set(h.append_replace, 'Value', 1);
set(h.selectedFramesMean, 'String', '1:2');
plot.temporal_operation_Callback([], [], 1);       % frame 7
gui.put('masks_in_frame', [cell(1, 6), {{'ROI_object_rectangle', [50 50 60 60], [1 0 0], '', 'x'}}]);
set(h.derivchoice, 'Value', 3);                    % magnitude
plot.apply_deriv_all_Callback([], [], []);
derived = gui.retr('derived');
old = derived{2, 7};
plot.remove_temporal_frame_Callback([], [], []);
testCase.verifyEqual(get(h.fileselector, 'Value'), 6);
for name = {'filepath', 'filename', 'framenum', 'framepart'}
    testCase.verifyEqual(size(gui.retr(name{1}), 1), 12, name{1});
end
testCase.verifyEqual(size(gui.retr('derived'), 2), 6);
testCase.verifyEqual(numel(gui.retr('masks_in_frame')), 6);
set(h.selectedFramesMean, 'String', '3:6');
plot.temporal_operation_Callback([], [], 1);       % frame 7 again, other frames
derived = gui.retr('derived');
testCase.verifyTrue(size(derived, 2) < 7 || isempty(derived{2, 7}) || ~isequal(derived{2, 7}, old), 'colour map of the removed frame');
% "replace all existing"
calculate('1:end');
set(h.append_replace, 'Value', 2);
set(h.selectedFramesMean, 'String', '1:end');
plot.temporal_operation_Callback([], [], 1);
testCase.verifyEqual(gui.retr('ismean'), [zeros(6, 1); 1]);
testCase.verifyEqual(size(gui.retr('resultslist'), 2), 7);
testCase.verifyEmpty(plot.turbulence_frames);
set(h.append_replace, 'Value', 1);
% a real frame cannot be removed
set(h.fileselector, 'Value', 2);
plot.remove_temporal_frame_Callback([], [], []);
testCase.verifyEqual(size(gui.retr('resultslist'), 2), 7);
set(h.derivchoice, 'Value', 1);
end

function test_reference_velocity_and_limits(testCase)
h = gui.gethand;
T = known_flow(testCase);
calculate('1:end');
rms = sqrt((T.uu + T.vv) / 2);
set(h.turbulence_show, 'Value', 3); plot.turbulence_show_Callback([], [], []);
helper_truth_verify(testCase, shown_map(7), 100 * rms ./ hypot(T.u, T.v), 1e-9, 'local mean velocity');
set(h.turbulence_reference, 'String', '2,5'); plot.turbulence_reference_Callback(h.turbulence_reference, [], []);
helper_truth_verify(testCase, shown_map(7), 100 * rms / 2.5, 1e-9, 'reference 2.5');
set(h.turbulence_reference, 'String', 'x'); plot.turbulence_reference_Callback(h.turbulence_reference, [], []);
testCase.verifyEqual(get(h.turbulence_reference, 'String'), '');
helper_truth_verify(testCase, shown_map(7), 100 * rms ./ hypot(T.u, T.v), 1e-9, 'empty again');
% colour limits: the same setting in both panels
set(h.autoscaler2, 'Value', 0); plot.turbulence_limits_Callback([], [], []);
testCase.verifyEqual(get(h.autoscaler, 'Value'), 0);
testCase.verifyEqual(char(get(h.mapscale_min2, 'Enable')), 'on');
set(h.mapscale_min2, 'String', '1,5'); set(h.mapscale_max2, 'String', '20'); plot.turbulence_limits_Callback([], [], []);
testCase.verifyEqual({get(h.mapscale_min, 'String'), get(h.mapscale_max, 'String')}, {'1.5', '20'});
bar = findall(getappdata(0, 'hgui'), 'Type', 'ColorBar');
labels = str2double(cellstr(bar.TickLabels));
testCase.verifyEqual([labels(1) labels(end)], [1.5 20]);
set(h.autoscaler, 'Value', 1); plot.autoscaler_Callback([], [], []);
testCase.verifyEqual(get(h.autoscaler2, 'Value'), 1);
testCase.verifyEqual(char(get(h.mapscale_min2, 'Enable')), 'off');
end

function test_phases_and_masks(testCase)
known_flow(testCase);
rectangle_mask = {'ROI_object_rectangle', [60 60 100 100], [1 0 0], '', 'x'};
gui.put('masks_in_frame', {rectangle_mask, {}, rectangle_mask, {}, rectangle_mask, {}});
calculate('[1:2:end;2:2:end]');
rl = gui.retr('resultslist');
filename = gui.retr('filename');
testCase.verifyEqual(filename([13 15]), {'TURBULENCE of frames 1:2:6 #1'; 'TURBULENCE of frames 2:2:6 #2'});
for p = 1:2
    c = cov([rl{3, p}(8, 9) rl{3, p + 2}(8, 9) rl{3, p + 4}(8, 9)], [rl{4, p}(8, 9) rl{4, p + 2}(8, 9) rl{4, p + 4}(8, 9)]);
    testCase.verifyEqual([rl{18, 6 + p}.uu(8, 9) rl{18, 6 + p}.uv(8, 9) rl{18, 6 + p}.vv(8, 9)], [c(1, 1) c(1, 2) c(2, 2)], 'RelTol', 1e-9);
end
masks = gui.retr('masks_in_frame');
testCase.verifyNotEmpty(masks{7}, 'masked in all frames of the phase');
testCase.verifyTrue(numel(masks) < 8 || isempty(masks{8}), 'not masked');
end

function test_exports(testCase)
h = gui.gethand;
folder = testCase.TestData.Dir;
T = known_flow(testCase);
calculate('1:end');
C = helper_truth_cases('short');
c = C(8);   % m/s, x left, y up, own origin
helper_gui_calibration(c, testCase.TestData.size);
E = expected(T, c);
names = {'tke', 'turbulence_intensity', 'reynolds_uv', '', '', 'stdev_u', 'stdev_v'};
ids = [1 2 3 6 7];
set(h.export_vort, 'Value', 1); set(h.add_header, 'Value', 1); set(h.addfileinfo, 'Value', 0); set(h.delimiter, 'Value', 1);
% ASCII: 5 more columns, only for the turbulence frame
export.file_save(7, 'turbulence.txt', folder, 1);
export.file_save(1, 'normal.txt', folder, 1);
lines = readlines(fullfile(folder, 'turbulence.txt'));
header = strsplit(lines(1), ',');
testCase.verifyEqual(header(end-4:end), ["TKE (turbulent kinetic energy) [(m/s)^2]", "Turbulence intensity [%]", ...
    "Reynolds shear stress u'v' [(m/s)^2]", "STDEV of u [m/s]", "STDEV of v [m/s]"]);
A = readmatrix(fullfile(folder, 'turbulence.txt'), 'NumHeaderLines', 1);
B = readmatrix(fullfile(folder, 'normal.txt'), 'NumHeaderLines', 1);
testCase.verifyEqual(size(A, 2), size(B, 2) + 5);
testCase.verifyEqual(numel(header), size(A, 2));
for k = 1:5
    helper_truth_verify(testCase, A(:, end - 5 + k), E{ids(k)}(:), 1e-6, ['ASCII ' names{ids(k)}]);
end
% Tecplot (sorted by y): the same values
set(h.export_vort_tec, 'Value', 1);
export.file_save(7, 'turbulence.dat', folder, 4);
txt = fileread(fullfile(folder, 'turbulence.dat'));
testCase.verifySubstring(txt, '"uncertainty_map", "tke", "turbulence_intensity", "reynolds_uv", "stdev_u", "stdev_v"');
D = readmatrix(fullfile(folder, 'turbulence.dat'), 'NumHeaderLines', 6, 'FileType', 'text', 'Delimiter', ' ');
helper_truth_verify(testCase, sort(D(:, end - 2)), sort(E{3}(:)), 1e-6, 'Tecplot reynolds_uv');
% VTK
export.file_save(7, 'turbulence.vtk', folder, 3);
for k = 1:5
    map = read_vtk_scalar(fullfile(folder, 'turbulence.vtk'), names{ids(k)}, numel(E{1}));
    helper_truth_verify(testCase, map(:), E{ids(k)}(:), 1e-6, ['VTK ' names{ids(k)}]);
end
% MAT file: one frame, all frames
set(h.export_mat_derivatives, 'Value', 1);
export.mat_file_save(7, 'one.mat', folder, 1);
export.mat_file_save(7, 'all.mat', folder, 2);
M = load(fullfile(folder, 'one.mat'));
N = load(fullfile(folder, 'all.mat'));
for k = 1:5
    helper_truth_verify(testCase, M.(names{ids(k)}), E{ids(k)}, 1e-9, ['MAT ' names{ids(k)}]);
    testCase.verifyEqual(cellfun(@isempty, N.(names{ids(k)}))', [true(1, 6) false]);
    helper_truth_verify(testCase, N.(names{ids(k)}){7}, E{ids(k)}, 1e-9, ['MAT, all frames: ' names{ids(k)}]);
end
testCase.verifyTrue(contains(strjoin(M.information, ' '), 'reynolds_uv = Reynolds shear stress'));
% workspace
evalc('export.write_workspace_Callback([], [], [])');
w = evalin('base', 'reynolds_uv');
helper_truth_verify(testCase, w{7}, E{3}, 1e-9, 'workspace');
evalin('base', 'clear tke turbulence_intensity reynolds_uv stdev_u stdev_v');
% without a turbulence frame there are no such variables
gui.put('displaywhat', 1);
set(h.fileselector, 'Value', 7); plot.remove_temporal_frame_Callback([], [], []);
export.mat_file_save(1, 'none.mat', folder, 2);
testCase.verifyFalse(isfield(load(fullfile(folder, 'none.mat')), 'tke'));
end

function test_extraction(testCase)
h = gui.gethand;
T = known_flow(testCase);
C = helper_truth_cases('short');
helper_gui_calibration(C(6), testCase.TestData.size);   % m/s, x right, y up
E = expected(T, C(6));
extract.poly_extract_Callback([], [], []);
testCase.verifyEqual(numel(get(h.extraction_choice, 'String')), 13, 'no turbulence statistics in the session');
calculate('1:end');
extract.poly_extract_Callback([], [], []);
items = get(h.extraction_choice, 'String');
testCase.verifyEqual(numel(items), 18);
% line through the vectors of a row
rl = gui.retr('resultslist');
x = double(rl{1, 1}); y = double(rl{2, 1});
gui.put('extract_type', 'extract_poly'); gui.put('xposition', x(9, [4 14])'); gui.put('yposition', y(9, [4 14])');
set(h.draw_what, 'Value', 1);
set(h.extraction_choice, 'Value', find(startsWith(items, 'Reynolds')));
caller.Tag = 7;
extract.plot_data_Callback(caller, [], []);
values = double(gui.retr('c'));
testCase.verifyEqual([values(1) values(end)], [E{3}(9, 4) E{3}(9, 14)], 'RelTol', 0.01, 'poly-line, ends');
% a frame without turbulence statistics: message, nothing extracted
setappdata(0, 'PIVlabTestLastMessage', []);
caller.Tag = 2;
extract.plot_data_Callback(caller, [], []);
message = getappdata(0, 'PIVlabTestLastMessage');
testCase.verifyEqual(message.title, 'No turbulence statistics');
% saving all frames writes only the turbulence frames
setappdata(0, 'parity_mock_file', {testCase.TestData.Dir, 'line.txt'});
set(h.extractLineAll, 'Value', 1); set(h.extractionLine_fileformat, 'Value', 2);
extract.save_data_Callback([], [], []);
files = dir(fullfile(testCase.TestData.Dir, 'line_*.txt'));
testCase.verifyEqual({files.name}, {'line_7.txt'});
set(h.extractLineAll, 'Value', 0);
% the entries before keep their meaning: v component, tangent velocity
set(h.extraction_choice, 'Value', 4);
caller.Tag = 1;
extract.plot_data_Callback(caller, [], []);
values = double(gui.retr('c'));
testCase.verifyEqual(values(1), rl{4, 1}(9, 4) * gui.retr('calv'), 'RelTol', 1e-3, 'v component');
testCase.verifyEqual(extract.selected_id(h.extraction_choice), 5);
% area
extract.area_panel_activation_Callback([], [], []);
items = get(h.extraction_choice_area, 'String');
testCase.verifyEqual(numel(items), 16);
set(h.extraction_choice_area, 'Value', find(startsWith(items, 'TKE')));
gui.put('extract_type', 'extract_rectangle_area');
gui.put('xposition', [x(7, 7) 64]); gui.put('yposition', [y(7, 7) 64]);   % x, width and y, height
[data, header] = extract.plot_data_area(7, 0);
testCase.assertNotEmpty(data);
testCase.verifyEqual(data{2}, mean(E{1}(7:11, 7:11), 'all'), 'RelTol', 0.02, 'area: mean TKE');
testCase.verifyTrue(contains(header{2}, '(m/s)^2'));
setappdata(0, 'parity_mock_file', {testCase.TestData.Dir, 'area.txt'});
set(h.extractAreaAll, 'Value', 1); set(h.extractionArea_fileformat, 'Value', 2);
extract.save_data_area_Callback([], [], []);
S = readcell(fullfile(testCase.TestData.Dir, 'area.txt'));
testCase.verifyEqual(size(S, 1), 2, 'header and one frame');
% a parameter that the last (turbulence) frame does not have: the other frames are saved, without a message
rl = gui.retr('resultslist');
for f = 1:6
    rl{15, f} = 0.01 * f * ones(size(x));
end
gui.put('resultslist', rl);
set(h.extraction_choice_area, 'Value', find(startsWith(items, 'Uncertainty')));
setappdata(0, 'PIVlabTestLastMessage', []);
setappdata(0, 'parity_mock_file', {testCase.TestData.Dir, 'area_uncertainty.txt'});
extract.save_data_area_Callback([], [], []);
S = readcell(fullfile(testCase.TestData.Dir, 'area_uncertainty.txt'));
testCase.verifyEqual(size(S, 1), 7, 'header and six frames');
testCase.verifyEmpty(getappdata(0, 'PIVlabTestLastMessage'));
set(h.extractAreaAll, 'Value', 0);
setappdata(0, 'parity_mock_file', []);
end

function test_session_and_api(testCase)
h = gui.gethand;
known_flow(testCase);
C = helper_truth_cases('short');
helper_gui_calibration(C(8), testCase.TestData.size);
calculate('1:end');
set(h.turbulence_show, 'Value', 4); plot.turbulence_show_Callback([], [], []);
set(h.turbulence_reference, 'String', '0.7');
file = fullfile(testCase.TestData.Dir, 'turbulence_gui.mat');
map = shown_map(7);
export.save_session_function(testCase.TestData.Dir, 'turbulence_gui.mat');
set(h.turbulence_reference, 'String', '');
import.load_session_Callback(1, file); drawnow;
testCase.verifyEqual(gui.retr('displaywhat'), 17);
testCase.verifyEqual(get(h.turbulence_reference, 'String'), '0.7');
gui.put('derived', []);
set(h.fileselector, 'Value', 7); gui.fileselector_Callback();
testCase.verifyEqual(shown_map(7), map, 'map after loading');
% API: same numbers, from the frame of the session and calculated again
r = pivlab.loadSession(file);
[~, m] = pivlab.derive(r, "reynolds_uv");
testCase.verifyEqual(m(:, :, 7), map, 'frame of the session');
testCase.verifyTrue(all(isnan(m(:, :, 1:6)), 'all'), 'real frames have no turbulence statistics');
[~, m] = pivlab.derive(pivlab.turbulence(r), "reynolds_uv");
testCase.verifyEqual(m, map, 'calculated by the API');
set(h.turbulence_reference, 'String', '');
end

function test_smoothed_velocities_are_used(testCase)
h = gui.gethand;
T = known_flow(testCase);
rl = gui.retr('resultslist');
rng(2);
for f = 1:6
    rl{3, f} = rl{3, f} + 0.3 * randn(size(T.u));
end
gui.put('resultslist', rl);
calculate('1:end');
set(h.smooth_mode, 'Value', 2); set(h.smooth_param, 'String', '1');
set(h.derivchoice, 'Value', 3);
plot.apply_deriv_all_Callback([], [], []);
calculate('1:end');
set(h.smooth_mode, 'Value', 1);
set(h.derivchoice, 'Value', 1);
rl = gui.retr('resultslist');
smoothed = cat(3, rl{10, 1:6});
helper_truth_verify(testCase, rl{18, 8}.uu, var(smoothed, 0, 3), 1e-9, 'smoothed velocities');
testCase.verifyLessThan(mean(rl{18, 8}.uu(:)), mean(rl{18, 7}.uu(:)));
end

%% ------------------------------------------------------------------ local functions

function T = known_flow(testCase)
% start of each test: 6 frames with the known flow, uncalibrated, nothing derived, no other frames
h = gui.gethand;
plot.remove_result_frames
rl = testCase.TestData.Analyzed;
x = double(rl{1, 1});
y = double(rl{2, 1});
F = helper_truth_field(helper_truth_flow('linear', testCase.TestData.size), x, y);
[row, col] = ndgrid(1:size(x, 1), 1:size(x, 2));
A = 0.2 + 0.03 * col;
B = 0.3 + 0.02 * row;
phi = 1.1;
T = struct('u', F.u, 'v', F.v, 'uu', A.^2 / 2 * 6 / 5, 'vv', B.^2 / 2 * 6 / 5, 'uv', A .* B * cos(phi) / 2 * 6 / 5);
rl = rl(:, 1:6);
for f = 1:6
    p = 2 * pi * (f - 1) / 6;
    rl{3, f} = F.u + A * cos(p);
    rl{4, f} = F.v + B * cos(p + phi);
    rl{5, f} = ones(size(x));
    for r = 7:size(rl, 1)
        rl{r, f} = [];
    end
    rl{12, f} = 0.8 * ones(size(x));
end
rl{15, 6} = [];
gui.put('resultslist', rl);
gui.put('ismean', []);
gui.put('derived', []);
gui.put('masks_in_frame', []);
gui.put('displaywhat', 1);
set(h.derivchoice, 'Value', 1);
set(h.fileselector, 'Value', 1);
gui.sliderrange(1);
set(h.turbulence_reference, 'String', '');
C = helper_truth_cases('short');
helper_gui_calibration(C(2), testCase.TestData.size);   % px, x right, y up
end

function calculate(selection)
h = gui.gethand;
set(h.selectedFramesTurbulence, 'String', selection);
plot.turbulence_calculate_Callback([], [], []);
drawnow;
end

function E = expected(T, c)
% the maps in the order of their numbers 15 to 21 (18, 19: stereo-PIV only)
fv = c.calxy / c.t;
E = cell(1, 7);
E{1} = 0.5 * (T.uu + T.vv) * fv^2;
E{2} = 100 * sqrt((T.uu + T.vv) / 2) ./ hypot(T.u, T.v);
E{3} = -c.sx * c.sy * T.uv * fv^2;   % v inside PIVlab is positive downward
E{6} = sqrt(T.uu) * fv;
E{7} = sqrt(T.vv) * fv;
end

function [map, id] = shown_map(frame)
id = gui.retr('displaywhat');
derived = gui.retr('derived');
map = derived{id - 1, frame};
end

function txt = colour_bar_text()
bar = findall(getappdata(0, 'hgui'), 'Type', 'ColorBar');
txt = '';
if ~isempty(bar)
    txt = char(bar(1).Label.String);
end
end

function values = read_vtk_scalar(file, name, n)
% binary big-endian float values after "SCALARS name float 1 / LOOKUP_TABLE default"
fid = fopen(file, 'r');
bytes = fread(fid, inf, '*uint8')';
fclose(fid);
key = uint8(sprintf('SCALARS %s float 1\nLOOKUP_TABLE default\n', name));
start = strfind(bytes, key) + numel(key);
values = double(swapbytes(typecast(bytes(start:start + 4 * n - 1), 'single')));
end
