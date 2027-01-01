function tests = test_core_no_silent_fallback
%TEST_CORE_NO_SILENT_FALLBACK Smoothing, local median filter and DCC never switch to another method without telling.
%   No PIVlab window.
%   Run with: run_pivlab_tests('test_core_no_silent_fallback')
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
helper_setup_once(testCase);
end

function teardownOnce(testCase)
helper_teardown_once(testCase);
end

function test_smoothing_uses_smoothn_or_stops(testCase)
rng(1)
u = randn(20, 30);
u(4, 5) = NaN;
smoothed = plot.smooth_spatial(u, u, 0.3, 1);
testCase.verifyEqual(smoothed, misc.smoothn(u, 0.3));
smoothed = plot.smooth_spatial(u, u, 0.3, 0);
testCase.verifyEqual(isnan(smoothed), isnan(u), 'the missing vector stays missing');
% smoothn does not accept a negative strength: error, no other smoothing method
testCase.verifyNotEmpty(helper_error_id(@() plot.smooth_spatial(u, u, -1, 1)));
end

function test_median_filter_of_a_single_vector(testCase)
% a single vector has no neighbours: it is kept, without a message
[text, u, v] = evalc('postproc.PIVlab_postproc(u=5, v=-3, do_local_median=1, neigh_thresh=3)');
testCase.verifyEqual([u v], [5 -3]);
testCase.verifyEmpty(text);
end

function test_dcc_peak_at_the_border(testCase)
% displacement of half an interrogation area: the peak is in the first row or column, where no fit is possible
rng(1)
A = uint8(255 * rand(128));
shifts = [0 -8; -8 0; 0 8; 8 0];
for k = 1:size(shifts, 1)
    for subpixfinder = 1:2
        B = circshift(A, shifts(k, :));
        [~, ~, u, v] = piv.piv_DCC(A, B, 16, 8, subpixfinder, zeros(128), []);
        testCase.verifyTrue(all(isnan([u(:); v(:)])), 'peak at the border: missing vector');
        B = circshift(A, shifts(k, :) / 2);
        [~, ~, u, v] = piv.piv_DCC(A, B, 16, 8, subpixfinder, zeros(128), []);
        testCase.verifyEqual(median([u(:) v(:)], 'omitnan'), fliplr(shifts(k, :)) / 2, 'AbsTol', 0.1);
    end
end
end
