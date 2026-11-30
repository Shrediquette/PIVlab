%% Saving of the OPTRONIS recordings from RAM in blocks (PIVlab_capture_OPTRONIS_save_blocks), without hardware
%
% A simulated camera (unittests/mocks_imaq) records with hardware trigger; every frame carries its trigger number
% in pixels (1,1) (low byte) and (1,2) (high byte), so the tests check which frame ended up in which file.
% No PIVlab window: a hidden figure stands in for it (appdata hgui: cancel_capture).
%
% Run with:
%   runtests('unittests/test_acq_optronis_save_blocks.m')

function tests = test_acq_optronis_save_blocks
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
testCase.TestData.Mocks = fullfile(helper_root, 'unittests', 'mocks_imaq');
addpath(testCase.TestData.Mocks); % in front of the Image Acquisition Toolbox (capture resources: project path)
testCase.TestData.old_hgui = getappdata(0, 'hgui');
testCase.TestData.fig = figure('Visible', 'off');
setappdata(0, 'hgui', testCase.TestData.fig);
testCase.TestData.display = uicontrol(testCase.TestData.fig, 'Style', 'text');
testCase.TestData.folder = tempname;
mkdir(testCase.TestData.folder);
end

function teardownOnce(testCase)
imaqreset();
setappdata(0, 'hgui', testCase.TestData.old_hgui);
delete(testCase.TestData.fig);
rmdir(testCase.TestData.folder, 's');
rmpath(testCase.TestData.Mocks);
end

function setup(testCase)
setappdata(testCase.TestData.fig, 'cancel_capture', 0);
end

function vid = record(n_frames)
% a finished recording of n_frames frames (trigger numbers 1..n_frames) in RAM
vids = record_cameras(n_frames, 1);
vid = vids{1};
end

function vids = record_cameras(n_frames, n_cameras)
% the same recording with n_cameras cameras (device k = camera k, in pixel (1,3) of every frame)
mock_imaq_setup(n_cameras, 2000);
vids = cell(1, n_cameras);
for k = 1:n_cameras
    vids{k} = videoinput('gentl', k, 'Mono8');
    vids{k}.ROIPosition = [0 0 64 48];
    vids{k}.FramesPerTrigger = n_frames;
    src = vids{k}.Source;
    src.TriggerMode = 'On';
    triggerconfig(vids{k}, 'hardware');
    start(vids{k});
end
timeout = tic;
for k = 1:n_cameras
    while vids{k}.FramesAcquired < n_frames && toc(timeout) < 10
        pause(0.05);
    end
end
end

function [number, camera] = trigger_number(file)
img = imread(file);
number = double(img(1,1)) + 256 * double(img(1,2));
camera = double(img(1,3));
end

function test_all_pairs_in_order(testCase)
% 250 pairs = 5 full blocks of 100 frames + 1 of 50 (+ the 2 extra frames of the recording); A = odd, B = even trigger
folder = fullfile(testCase.TestData.folder, 'all');
mkdir(folder);
vid = record(502);
[saved, timestamps] = PIVlab_capture_OPTRONIS_save_blocks(vid, 500, folder, testCase.TestData.display, 1, false, false);
verifyEqual(testCase, saved, 250);
verifyEqual(testCase, timestamps, {[]});
verifyEqual(testCase, numel(dir(fullfile(folder, '*.tif'))), 500);
for pair = [0 1 49 50 51 99 100 249]
    name = fullfile(folder, sprintf('PIVlab_%04d', pair));
    verifyEqual(testCase, trigger_number([name '_A.tif']), 2*pair + 1, sprintf('pair %d A', pair));
    verifyEqual(testCase, trigger_number([name '_B.tif']), 2*pair + 2, sprintf('pair %d B', pair));
end
verifyEqual(testCase, vid.FramesAvailable, 0, 'the 2 extra frames are flushed');
end

function test_timestamps_of_every_frame(testCase)
folder = fullfile(testCase.TestData.folder, 'stamps');
mkdir(folder);
vid = record(132);
[saved, timestamps] = PIVlab_capture_OPTRONIS_save_blocks(vid, 130, folder, testCase.TestData.display, 1, false, true);
verifyEqual(testCase, saved, 65);
verifyEqual(testCase, numel(timestamps{1}), 130, 'one timestamp per saved frame');
PIVlab_capture_OPTRONIS_check_timestamps(timestamps{1}, 2000, 65); % only that it runs (mock frames carry no counter)
PIVlab_capture_OPTRONIS_check_timestamps([], 2000, 65); % nothing to check
end

function test_stereo(testCase)
% two cameras (BitFlow Cyclone stereo): camera k into folder k, the same pairs in both, timestamps per camera
folders = {fullfile(testCase.TestData.folder, 'cam1'), fullfile(testCase.TestData.folder, 'cam2')};
mkdir(folders{1});
mkdir(folders{2});
vids = record_cameras(152, 2);
[saved, timestamps] = PIVlab_capture_OPTRONIS_save_blocks(vids, 150, folders, testCase.TestData.display, 1, false, true);
verifyEqual(testCase, saved, 75);
for k = 1:2
    verifyEqual(testCase, numel(dir(fullfile(folders{k}, '*.tif'))), 150, sprintf('camera %d files', k));
    verifyEqual(testCase, numel(timestamps{k}), 150, sprintf('camera %d timestamps', k));
    for pair = [0 49 50 74]
        name = fullfile(folders{k}, sprintf('PIVlab_%04d', pair));
        [number, camera] = trigger_number([name '_A.tif']);
        verifyEqual(testCase, [number camera], [2*pair+1 k], sprintf('camera %d pair %d A', k, pair));
        [number, camera] = trigger_number([name '_B.tif']);
        verifyEqual(testCase, [number camera], [2*pair+2 k], sprintf('camera %d pair %d B', k, pair));
    end
    verifyEqual(testCase, vids{k}.FramesAvailable, 0, sprintf('camera %d flushed', k));
end
end

function test_abort(testCase)
% Abort before saving: nothing saved, the RAM is freed
folder = fullfile(testCase.TestData.folder, 'abort');
mkdir(folder);
vid = record(102);
setappdata(testCase.TestData.fig, 'cancel_capture', 1);
saved = PIVlab_capture_OPTRONIS_save_blocks(vid, 100, folder, testCase.TestData.display, 1, false, false);
verifyEqual(testCase, saved, 0);
verifyEmpty(testCase, dir(fullfile(folder, '*.tif')));
verifyEqual(testCase, vid.FramesAvailable, 0);
verifySubstring(testCase, get(testCase.TestData.display, 'String'), 'Saving aborted');
end

function test_skipped_frame_check_runs(testCase)
% the check needs frames of the first block; the simulated A and B frames correlate equally, so whether it
% removes the first frame is not defined here: the pairs stay complete and in order either way
folder = fullfile(testCase.TestData.folder, 'skip');
mkdir(folder);
vid = record(102);
saved = PIVlab_capture_OPTRONIS_save_blocks(vid, 100, folder, testCase.TestData.display, 1, true, false);
verifyEqual(testCase, saved, 50);
first = trigger_number(fullfile(folder, 'PIVlab_0000_A.tif'));
verifyTrue(testCase, any(first == [1 2]));
verifyEqual(testCase, trigger_number(fullfile(folder, 'PIVlab_0049_B.tif')), first + 99, 'consecutive frames, also across the cut');
end

function test_max_possible_images(testCase)
% RAM check: no copy of the whole recording for saving any more, only two blocks of the save functions
[~, systemview] = memory;
free_GB = systemview.PhysicalMemory.Available / 1024^3;
frame_GB = 1920 * 1080 / 1024^3;
expected = floor(((free_GB - 0.5) / frame_GB - 2*PIVlab_capture_save_block_frames) / 2);
n = PIVlab_capture_max_possible_images([1 1 1920 1080], 8);
verifyLessThan(testCase, abs(n - expected), 0.01 * expected + 20, '8 bit'); % free RAM changes a little
n16 = PIVlab_capture_max_possible_images([1 1 1920 1080], 10);
verifyLessThan(testCase, abs(n16 - n/2), 0.01 * n + 60, '10 bit is stored as uint16');
verifyEqual(testCase, PIVlab_capture_max_possible_images([1 1 1e5 1e5], 8), 0, 'never negative');
n_bitflow = PIVlab_capture_max_possible_images([1 1 1920 1080], 8, 0.25);
verifyLessThan(testCase, abs(n_bitflow - n/1.25), 0.01 * n + 20, 'BitFlow: grabber buffers of a quarter of the frames');
end
