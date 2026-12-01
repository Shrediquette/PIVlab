%% Tests of the missing-frame checks after a recording, no hardware, no GUI
%
% acquisition.missing_frames: from the arrival times of the frames on the PC (late, never early).
% acquisition.missing_frames_camera: from the camera timestamps of the frames (exact).
% Measured 2026-12-01 (OPTOcam 2/80 v2, 160 fps, 20000 frames, nothing lost): the PC sometimes falls behind by
% up to 185 ms and then receives several frames at once. The old check counted that as missing frames.
%
% Run with:
%   runtests('unittests/test_acq_missing_frames.m')

function tests = test_acq_missing_frames
tests = functiontests(localfunctions);
end

function setupOnce(~)
addpath(helper_root());
end

% -------------------------------------------------------------------------

function test_no_frame_missing(testCase)
t = arrival_times(2000, 160, []);
[n, first] = acquisition.missing_frames(t, 160);
verifyEqual(testCase, n, 0);
verifyEmpty(testCase, first);
end

function test_one_frame_missing(testCase)
t = arrival_times(2000, 160, 700); % trigger 700 ignored
[n, first] = acquisition.missing_frames(t, 160);
verifyEqual(testCase, n, 1);
verifyEqual(testCase, first, 700, 'first frame after the gap');
end

function test_pc_falls_behind_and_catches_up(testCase)
% 185 ms late (30 frames), then 1.35 ms per frame until caught up (as measured): nothing missing
t = arrival_times(4000, 160, []);
t = with_backlog(t, 1000, 0.185, 0.00135);
t = with_backlog(t, 2500, 0.150, 0.00135);
verifyEqual(testCase, acquisition.missing_frames(t, 160), 0, 'delays that are caught up are not missing frames');
end

function test_missing_frame_during_backlog(testCase)
t = arrival_times(4000, 160, 1500);
t = with_backlog(t, 1450, 0.185, 0.00135);
verifyEqual(testCase, acquisition.missing_frames(t, 160), 1);
end

function test_real_recording(testCase)
% arrival times of a real recording (OPTOcam 2/80 v2, 160 fps, 20000 frames, camera timestamps: nothing lost):
% the PC falls behind several times and catches up slowly (the old check reported 9 missing frames)
s = load(fullfile(helper_root(), 'unittests', 'optocam_2_80_v2_arrival_times_160fps.mat'));
verifyEqual(testCase, acquisition.missing_frames(s.host_t, 160), 0, 'nothing lost');
t = s.host_t;
t([5000 12000]) = []; % two frames lost
[n, first] = acquisition.missing_frames(t, 160);
verifyEqual(testCase, n, 2);
verifyEqual(testCase, first, 5000, 'AbsTol', 2, 'first frame after the first gap');
end

function test_clock_drift(testCase)
% synchronizer and PC clocks differ: 0.3 frame periods in 40 s (measured), in both directions
for sign = [1 -1]
    t = arrival_times(6400, 160, []);
    t = t .* (1 + sign * 0.3 / 6400);
    verifyEqual(testCase, acquisition.missing_frames(t, 160), 0, sprintf('drift %+d', sign));
end
end

function test_camera_timestamps(testCase)
t = (0:999)' / 160;
verifyEqual(testCase, acquisition.missing_frames_camera(t, 160), 0);
t(500:end) = t(500:end) + 2 / 160; % two triggers ignored before frame 500
[n, first] = acquisition.missing_frames_camera(t, 160);
verifyEqual(testCase, n, 2);
verifyEqual(testCase, first, 500);
t = (0:999)' / 160 + 2e-6 * randn(1000, 1); % trigger jitter of a few us
verifyEqual(testCase, acquisition.missing_frames_camera(t, 160), 0, 'jitter');
verifyEqual(testCase, acquisition.missing_frames_camera([], 160), 0, 'no frames');
% missing_frames uses the camera timestamps when there is one for every frame, else the arrival times
cam = (0:999)' / 160;
cam(500:end) = cam(500:end) + 1 / 160;
pc = (0:999)' / 160 + 0.002;
verifyEqual(testCase, acquisition.missing_frames(pc, 160, cam), 1, 'camera timestamps');
verifyEqual(testCase, acquisition.missing_frames(pc, 160, cam(1:500)), 0, 'incomplete timestamps: arrival times');
verifyEqual(testCase, acquisition.missing_frames(pc, 160, []), 0, 'no timestamps: arrival times');
end

function test_chunk_timestamps(testCase)
meta = struct('AbsTime', {1, 2}, 'ChunkData', {struct('Timestamp', uint64(1e9)), struct('Timestamp', uint64(1.00625e9))});
verifyEqual(testCase, acquisition.chunk_timestamps(meta), [1; 1.00625], 'AbsTol', 1e-12);
verifyEmpty(testCase, acquisition.chunk_timestamps(struct('AbsTime', {1, 2})), 'no chunk data');
verifyEmpty(testCase, acquisition.chunk_timestamps(struct('ChunkData', {struct('Timestamp', 1), []})), 'one frame without');
end

% -------------------------------------------------------------------------

function t = arrival_times(n_frames, frame_rate, ignored_triggers)
% arrival times of the frames on the PC: trigger time + 2 ms transfer + up to 1 ms jitter (never early)
triggers = (0:n_frames + numel(ignored_triggers) - 1)';
triggers(ignored_triggers) = [];
rng(1);
t = triggers / frame_rate + 0.002 + 0.001 * rand(n_frames, 1);
end

function t = with_backlog(t, first, delay, catch_up_period)
% from frame first on, the PC is delay late; then it receives one frame every catch_up_period until caught up
late = t(first) + delay;
k = first;
while k <= numel(t) && late > t(k)
    t(k) = late;
    late = late + catch_up_period;
    k = k + 1;
end
end
