function tests = test_core_missing_vectors_message
%TEST_CORE_MISSING_VECTORS_MESSAGE The message "Your dataset contains NaNs" of plot.derivative_calc appears
%   only when vectors are missing, and not while all frames are calculated or exported. No PIVlab window:
%   an invisible figure holds the controls and the results.
%   Run with: results = runtests('unittests/test_core_missing_vectors_message.m')
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
helper_setup_once(testCase);
end

function teardownOnce(testCase)
helper_teardown_once(testCase);
end

function setup(testCase)
fig = figure('Visible', 'off');
testCase.TestData.Figure = fig;
setappdata(0, 'hgui', fig);
edits = {'subtr_u', '0'; 'subtr_v', '0'; 'smooth_param', '0.2'};
for k = 1:size(edits, 1)
    uicontrol(fig, 'Style', 'edit', 'Tag', edits{k, 1}, 'String', edits{k, 2});
end
uicontrol(fig, 'Style', 'checkbox', 'Tag', 'interpol_missing', 'Value', 0);
uicontrol(fig, 'Style', 'popupmenu', 'Tag', 'smooth_mode', 'String', {'None', '2D', 'time', '2D + time'});
uicontrol(fig, 'Style', 'popupmenu', 'Tag', 'x_axis_direction', 'String', {'right', 'left'});
uicontrol(fig, 'Style', 'popupmenu', 'Tag', 'y_axis_direction', 'String', {'bottom', 'top'});
buttons = {'apply_deriv_all', 'ascii_all', 'tecplot_all', 'save_mat_all'};
for k = 1:numel(buttons)
    uicontrol(fig, 'Style', 'pushbutton', 'Tag', buttons{k}, 'String', 'All frames');
end
gui.put('calu', 1);
gui.put('calv', 1);
gui.put('calxy', 1);
gui.put('derived', {});
gui.put('alreadydisplayed', 0);
end

function teardown(testCase)
delete(testCase.TestData.Figure);
rmappdata(0, 'hgui');
end

function test_complete_vectors(testCase)
put_results(false, false);
testCase.verifyEqual(message_of_frame(), '', 'no vector is missing');
end

function test_missing_vectors(testCase)
put_results(true, false);
testCase.verifySubstring(message_of_frame(), 'Your dataset contains NaNs');
testCase.verifyEqual(message_of_frame(), '', 'only once');
end

function test_masked_vectors_are_not_missing(testCase)
put_results(false, true);
testCase.verifyEqual(message_of_frame(), '', 'masked vectors cannot be interpolated');
put_results(true, true);
testCase.verifySubstring(message_of_frame(), 'Your dataset contains NaNs', 'masked and missing vectors');
end

function test_missing_vectors_interpolated(testCase)
h = gui.gethand;
set(h.interpol_missing, 'Value', 1);
put_results(false, false);
testCase.verifyEqual(message_of_frame(), '', 'no vector is missing');
put_results(true, false);
testCase.verifySubstring(message_of_frame(), 'Missing vectors are interpolated');
end

function test_no_message_for_all_frames(testCase)
h = gui.gethand;
for interpolate = 0:1
    set(h.interpol_missing, 'Value', interpolate);
    put_results(true, false);
    setappdata(0, 'PIVlabTestLastMessage', struct('message', ''));
    plot.derivative_calc(1, 2, 0, false, true);
    last = getappdata(0, 'PIVlabTestLastMessage');
    testCase.verifyEqual(last.message, '', sprintf('all frames, interpolation %d', interpolate));
    testCase.verifySubstring(message_of_frame(), 'Your dataset contains NaNs', 'a single frame afterwards');
    gui.put('alreadydisplayed', 0);
end
end

function test_no_correlation_coefficient(testCase)
% DCC and optical flow: the map has only NaN, the display parameter is "not available"
put_results(false, false);
resultslist = gui.retr('resultslist');
resultslist{12, 1} = nan(size(resultslist{1, 1}));
gui.put('resultslist', resultslist);
plot.derivative_calc(1, 12, 0);
derived = gui.retr('derived');
testCase.verifyEmpty(derived{11, 1});
resultslist{12, 1}(2, 2) = 0.7;
gui.put('resultslist', resultslist);
plot.derivative_calc(1, 12, 0);
derived = gui.retr('derived');
testCase.verifyEqual(derived{11, 1}, resultslist{12, 1});
end

% -------------------------------------------------------------------------

function put_results(missing, masked)
[x, y] = meshgrid(16:16:160, 16:16:128);
u = 2 + x / 100;
v = 1 + y / 100;
typevector = ones(size(x));
if missing
    u(3, 4) = NaN;
    v(3, 4) = NaN;
end
if masked
    u(1, 1:3) = NaN;
    v(1, 1:3) = NaN;
    typevector(1, 1:3) = 0;
end
resultslist = cell(12, 1);
resultslist{1, 1} = x;
resultslist{2, 1} = y;
resultslist{3, 1} = u;
resultslist{4, 1} = v;
resultslist{5, 1} = typevector;
gui.put('resultslist', resultslist);
end

function message = message_of_frame()
% the message that appears while the vorticity of one frame is calculated ('' = none)
setappdata(0, 'PIVlabTestLastMessage', struct('message', ''));
plot.derivative_calc(1, 2, 0);
last = getappdata(0, 'PIVlabTestLastMessage');
message = last.message;
end
