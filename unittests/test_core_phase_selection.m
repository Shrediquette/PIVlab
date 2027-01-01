function tests = test_core_phase_selection
%TEST_CORE_PHASE_SELECTION Frames of the phase average (plot.phase_selection): only the selected frames are
%   used, each in the right phase. No PIVlab window. (The button itself: test_gui_workflow.)
%   Run with: results = runtests('unittests/test_core_phase_selection.m')
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
helper_setup_once(testCase);
end

function teardownOnce(testCase)
helper_teardown_once(testCase);
end

function test_all_frames(testCase)
verify_phases(testCase, '1:end', 3, 12, {[1 4 7 10], [2 5 8 11], [3 6 9 12]});
verify_phases(testCase, '1:10', 3, 12, {[1 4 7 10], [2 5 8], [3 6 9]});
verify_phases(testCase, '1:end', 1, 4, {1:4});
end

function test_start_frame(testCase)
verify_phases(testCase, '101:112', 3, 200, {[101 104 107 110], [102 105 108 111], [103 106 109 112]});
verify_phases(testCase, '101:end', 3, 112, {[101 104 107 110], [102 105 108 111], [103 106 109 112]});
verify_phases(testCase, '3-8', 2, 12, {[3 5 7], [4 6 8]});
verify_phases(testCase, '3-end', 2, 8, {[3 5 7], [4 6 8]});
end

function test_gaps(testCase)
% one period left out
verify_phases(testCase, '1:3,7:12', 3, 12, {[1 7 10], [2 8 11], [3 9 12]});
% one frame left out: the frames after it keep their phase
verify_phases(testCase, '1:4,6:9', 3, 12, {[1 4 7], [2 8], [3 6 9]});
% any order, a frame entered twice is used once
verify_phases(testCase, '7:12,1:3,1', 3, 12, {[1 7 10], [2 8 11], [3 9 12]});
end

function test_wrong_input(testCase)
wrong = {'', 3; 'abc', 3; '1.5:4', 3; '[1:3;4:6]', 3; '1:12', 0; '1:12', 2.5; '1:12', NaN};
for k = 1:size(wrong, 1)
    [selection, message] = plot.phase_selection(wrong{k, 1}, wrong{k, 2}, 12);
    testCase.verifyEmpty(selection, wrong{k, 1});
    testCase.verifyNotEmpty(message, wrong{k, 1});
end
% a phase without any frame
[selection, message] = plot.phase_selection('1:2', 3, 12);
testCase.verifyEmpty(selection);
testCase.verifySubstring(message, 'phase 3');
end

% -------------------------------------------------------------------------

function verify_phases(testCase, text, frames_per_period, last_frame, expected)
[selection, message] = plot.phase_selection(text, frames_per_period, last_frame);
testCase.verifyEmpty(message, text);
[rows, ~, ok] = misc.parse_frame_selection(selection, last_frame); % as plot.temporal_operation reads it
testCase.verifyTrue(ok, selection);
testCase.verifyEqual(rows, expected, [text ' -> ' selection]);
end
