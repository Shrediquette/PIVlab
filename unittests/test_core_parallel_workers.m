function tests = test_core_parallel_workers
%TEST_CORE_PARALLEL_WORKERS The number of parallel workers (misc.parallel_workers): automatic number,
%   choice of the user, and that the MATLAB profile has no influence and is not changed.
%   Run with: results = runtests('unittests/test_core_parallel_workers.m')
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
helper_setup_once(testCase);
end

function teardownOnce(testCase)
delete(gcp('nocreate'));
helper_teardown_once(testCase);
end

function setup(~)
setappdata(0, 'PIVlab_test_preferences', struct());
end

function test_automatic_number(testCase)
testCase.verifyEqual(misc.automatic_workers(24, 128), 24);
testCase.verifyEqual(misc.automatic_workers(10, 7.8), 3, 'little memory');
testCase.verifyEqual(misc.automatic_workers(8, 4), 2, 'very little memory');
testCase.verifyEqual(misc.automatic_workers(8, NaN), 8, 'Mac, Linux');
end

function test_choice_of_the_user(testCase)
[workers, automatic, cores] = misc.parallel_workers;
testCase.verifyEqual(workers, automatic);
testCase.verifyLessThanOrEqual(automatic, cores);
gui.set_preference('parallel_workers', 2);
testCase.verifyEqual(misc.parallel_workers, 2);
gui.set_preference('parallel_workers', 1000); % e.g. chosen on another computer
testCase.verifyEqual(misc.parallel_workers, cores);
gui.set_preference('parallel_workers', []);
testCase.verifyEqual(misc.parallel_workers, automatic);
end

function test_pool_does_not_use_the_profile(testCase)
testCase.assumeTrue(misc.has_toolbox('Parallel Computing Toolbox'));
c = parcluster('Processes');
in_profile = c.NumWorkers;
gui.set_preference('parallel_workers', 2);
misc.pivparpool('close')
testCase.verifyEqual(misc.pivparpool('size'), 0);
misc.pivparpool('open')
testCase.verifyEqual(misc.pivparpool('size'), 2);
misc.pivparpool('close')
misc.pivparpool('open', 3)
testCase.verifyEqual(misc.pivparpool('size'), 3);
misc.pivparpool('close')
c = parcluster('Processes');
testCase.verifyEqual(c.NumWorkers, in_profile, 'the profile of the user is not changed');
end

function test_speed_test(testCase)
testCase.verifyEqual(misc.fewest_fast_workers([0 2 4 8 16], [1 2 3.9 4 3]), 4);
testCase.verifyEqual(misc.fewest_fast_workers([0 2], [5 3]), 0);
testCase.verifyEqual(misc.fewest_fast_workers([0 2 3], [143 100 134]), 3, 'similar speed: with workers');
testCase.verifyEqual(misc.fewest_fast_workers(0, 5), 0, 'no Parallel Computing Toolbox');
% the processor is only recommended if it is clearly faster than the graphics card
four = struct('rust', {0 0 1 1}, 'card', {0 1 0 1});
best = misc.speed_recommendation(four, [0 2 8], [1 1 2; 3 3 3; 4 3 20; 9 10 10]);
testCase.verifyEqual(best, struct('workers', 8, 'card', false));
best = misc.speed_recommendation(four, [0 2 8], [1 1 2; 3 3 3; 4 3 10; 4 6 10]);
testCase.verifyEqual(best, struct('workers', 8, 'card', true));
best = misc.speed_recommendation(four(1), 0, 5);
testCase.verifyEqual(best, struct('workers', 0, 'card', true));
versions = misc.speed_versions("fft");
testCase.verifyEqual(versions(1).name, 'MATLAB');
src = misc.speed_images(testCase.TestData.Dir, [400 400]);
if misc.has_toolbox('Parallel Computing Toolbox')
    misc.pivparpool('close')
    misc.pivparpool('open', 3)
    testCase.verifyTrue(isnan(misc.measure_speed(src, misc.speed_settings("fft", versions(1)), 2, 20, 1, @cancel_at_once)));
end
testCase.verifyTrue(isnan(misc.measure_speed(src, misc.speed_settings("fft", versions(1)), 0, 20, 1, @cancel_at_once)));
testCase.verifyEqual(misc.speed_worker(src, misc.speed_settings("fft", versions(1)), 0, 3), 3, 'at least 3 image pairs');
for algorithm = ["fft" "lsm"]
    for k = 1:numel(versions)
        s = misc.speed_settings(algorithm, versions(k));
        testCase.verifyGreaterThan(misc.measure_speed(src, s, 0, 0, 1), 0);
        if misc.has_toolbox('Parallel Computing Toolbox')
            testCase.verifyGreaterThan(misc.measure_speed(src, s, 2, 0, 1), 0);
        end
    end
end
end

function stop = cancel_at_once
stop = true;
end
