function rt = realtime_piv(rt, source, bits, enabled)
%REALTIME_PIV Live displacement in the PIV preview ("Displacement"). Called by the capture loop of the camera.
%   rt = acquisition.realtime_piv(rt, source, bits, enabled)
%   rt        state; [] = not running
%   source    videoinput of the camera (one frame per trigger: A, B, A, B, ...), or {A, B}: grey images of a camera
%             without synchronizer (webcam)
%   bits      bit depth of the images
%   enabled   false: stop the calculation and remove the overlay (rt = [])
%   While it runs, it takes all frames out of the memory of the camera (instead of flushdata).
%
%   Every call returns at once: the newest image pair is analysed in the background, one pair at a time, and shown by
%   the first call after it is ready. Rust calculates (piv_rust.live_start). If that is not possible, MATLAB does it on a
%   background worker (acquisition.realtime_calculate), with the graphics card or the processor.
%   When the calculation of an image pair fails, the pair is skipped; 5 failures in a row stop the display of the
%   displacement. Other errors stop it at once. The camera always goes on.
if ~enabled
    if ~isempty(rt)
        cancel_job(rt);
        acquisition.realtime_overlay(rt.overlay);
    end
    rt = [];
    return
end
if isempty(rt)
    rt = new_state(bits, ~iscell(source));
end
if ~isempty(rt.failed)
    if ~iscell(source)
        flushdata(source);
    end
    return
end
try
    if iscell(source)
        rt = step_with_pair(rt, source{1}, source{2});
    else
        rt = one_step(rt, source);
    end
catch ME
    disp(getReport(ME, 'extended', 'hyperlinks', 'off'))
    rt = give_up(rt, ['Displacement stopped: ' ME.message]);
end
end

function rt = new_state(bits, with_synchronizer)
rt = struct('bits', bits, 'use_rust', piv_rust.available, 'use_gpu', 0, 'restarts', 0, 'laser_was_off', false, 'binning', [], ...
    'job', [], 'background', true, 'result_times', [], 'overlay', [], 'history', [], 'average', [], 'text_time', -Inf, 'failures', 0, 'failure_shown', false, 'failed', '');
rt.use_gpu = card_possible(rt.use_rust);
rt.min_correlation = 0;
if ~with_synchronizer
    rt.pulse_distance = []; % no pulse distance to suggest
    rt.limits = [];
    rt.min_correlation = 0.5; % no vectors in areas without structure; same value as the default of the correlation filter
    return
end
handles = gui.gethand;
rates = get(handles.ac_fps, 'String');
rt.frame_rate = str2double(rates(get(handles.ac_fps, 'Value')));
rt.pulse_distance = str2double(get(handles.ac_interpuls, 'String'));
shortest = gui.retr('min_allowed_interframe');
if isempty(shortest)
    shortest = 1;
end
rt.limits = [shortest, 1e6 / rt.frame_rate];
rt.reader = acquisition.realtime_read_pair([], rt.frame_rate);
end

function possible = card_possible(use_rust)
if gui.get_preference('always_processor', 0) == 1
    possible = 0;
elseif use_rust
    possible = double(piv_rust.gpu_available);
else
    possible = double(piv.gpu_available);
end
end

function rt = step_with_pair(rt, A, B)
% camera without synchronizer: the capture loop knows A and B
[rt, r] = fetch_result(rt);
if isempty(rt.job) && ~isequal(A, B) % equal: the camera did not deliver a new image
    [rt, r] = start_calculation(rt, A, B, r);
end
if ~isempty(r)
    rt = show_result(rt, r);
end
end

function rt = one_step(rt, vid)
%% laser switched off / on: the order of the images starts again
if ~isequal(gui.retr('laser_running'), 1)
    flushdata(vid);
    rt.laser_was_off = true;
    rt.history = [];
    rt.average = [];
    rt = show_message(rt, 'Displacement: the laser is off');
    return
end
if rt.laser_was_off
    rt = restart_camera(rt, vid);
    rt.laser_was_off = false;
end
%% result of the background calculation
rt.reader = acquisition.realtime_read_pair(rt.reader, vid, false); % takes some time: the result may be ready after it
[rt, r] = fetch_result(rt);
%% newest image pair
[rt.reader, A, B] = acquisition.realtime_read_pair(rt.reader, vid, isempty(rt.job));
if strcmp(rt.reader.order.state, 'lost')
    if rt.reader.order.number > 0
        rt = give_up(rt, 'Displacement stopped: images were lost. Untick and tick "Displacement" to start again');
    elseif rt.restarts >= 2
        rt = give_up(rt, 'Displacement stopped: the order of the images is not known');
    else % ticked while the camera was running: the frames before are unknown, so start again with an A image
        rt.restarts = rt.restarts + 1;
        rt = restart_camera(rt, vid);
    end
    return
end
%% next calculation
if ~isempty(A)
    [rt, r] = start_calculation(rt, A, B, r);
end
if strcmp(rt.reader.order.state, 'checking')
    rt = show_message(rt, 'Displacement: images arrive late, checking their order...');
elseif ~isempty(r)
    rt = show_result(rt, r);
end
end

function [rt, r] = fetch_result(rt)
% r: result of the background calculation, [] = not ready
r = [];
if isstruct(rt.job) % Rust
    try
        r = piv_rust.live_result(rt.job, rt.min_correlation);
        if ~isempty(r)
            rt.job = [];
        end
    catch ME
        rt.job = [];
        rt = rust_failed(rt, ME);
    end
elseif ~isempty(rt.job) && strcmp(rt.job.State, 'finished')
    job = rt.job;
    rt.job = [];
    try
        r = fetchOutputs(job);
        rt.failures = 0;
    catch ME
        rt = calculation_failed(rt, ME);
    end
end
end

function rt = rust_failed(rt, ME)
% MATLAB calculates from now on
disp(['Displacement: the Rust version failed, MATLAB calculates. ' ME.message])
rt.use_rust = false;
rt.use_gpu = card_possible(false);
rt.binning = [];
end

function rt = calculation_failed(rt, ME)
if ~isempty(ME.cause) % fetchOutputs: the error of the calculation
    ME = ME.cause{1};
end
rt.failures = rt.failures + 1;
if rt.failures >= 5
    error('acquisition:realtime_piv:calculation', '%s', ME.message) % stops the display
end
if ~rt.failure_shown
    disp('Displacement: image pair skipped.')
    disp(getReport(ME, 'extended', 'hyperlinks', 'off'))
    rt.failure_shown = true;
end
end

function [rt, r] = start_calculation(rt, A, B, r)
% in the background; without a background worker, the result r is ready at once
if isempty(rt.binning)
    rt.binning = acquisition.realtime_binning([], size(A), rt.use_rust || rt.use_gpu);
end
if rt.use_rust
    try
        rt.job = piv_rust.live_start(A, B, rt.binning.value, rt.use_gpu, rt.bits);
        return
    catch ME
        rt = rust_failed(rt, ME);
        rt.binning = acquisition.realtime_binning([], size(A), rt.use_gpu);
    end
end
if rt.background
    try
        rt.job = parfeval(backgroundPool, @acquisition.realtime_calculate, 1, A, B, rt.binning.value, rt.use_gpu, rt.bits, rt.min_correlation);
    catch ME
        disp(['Displacement: no background worker, the calculation runs in the capture loop. ' ME.message])
        rt.background = false;
    end
end
if ~rt.background
    try
        r = acquisition.realtime_calculate(A, B, rt.binning.value, rt.use_gpu, rt.bits, rt.min_correlation);
        rt.failures = 0;
    catch ME
        rt = calculation_failed(rt, ME);
    end
end
end

function rt = show_result(rt, r)
if rt.use_gpu && ~r.use_gpu % the graphics card failed
    rt.use_gpu = 0;
    if ~rt.use_rust
        rt.binning = [];
    end
elseif ~isempty(rt.result_times) && ~isempty(rt.binning) && r.binning == rt.binning.value % the first call takes longer (start of the graphics card)
    rt.binning = acquisition.realtime_binning(rt.binning, r.duration);
end
rt.result_times = [rt.result_times, posixtime(datetime('now'))];
rt.result_times = rt.result_times(max(1, end - 10) : end);
rate = 0;
if numel(rt.result_times) > 1
    rate = (numel(rt.result_times) - 1) / (rt.result_times(end) - rt.result_times(1));
end
[rt.history, hint] = acquisition.realtime_hint(rt.history, r.u, r.v, rt.pulse_distance, rt.limits);
[rt.average, average] = acquisition.realtime_average(rt.average, rt.result_times(end), r.u, r.v);
texts = [];
if rt.result_times(end) - rt.text_time > 0.45 % new text about twice per second, readable by eye; new arrows with every result
    rt.text_time = rt.result_times(end);
    where = 'MATLAB, processor';
    if rt.use_rust && r.use_gpu
        where = 'Rust, graphics card';
    elseif rt.use_rust
        where = 'Rust, processor';
    elseif r.use_gpu
        where = 'MATLAB, graphics card';
    end
    texts.numbers = {number_line('u', average.u), number_line('v', average.v)};
    texts.status = {range_line('u', average.u), range_line('v', average.v), ...
        sprintf('Binning %d, interrogation area %s px', r.binning, strjoin(string(r.window), ' + ')), ...
        sprintf('%.0f %% valid, %.1f updates/s (%s)', 100 * r.valid, rate, where)};
    texts.hint = hint;
end
rt.overlay = acquisition.realtime_overlay(rt.overlay, gui.retr('pivlab_axis'), r, texts);
end

function line = number_line(name, average)
line = sprintf('%s mean: %+.2f px', name, average(1));
end

function line = range_line(name, average)
line = sprintf('%s: min %+.2f, max %+.2f, std %.2f px', name, average(2), average(3), average(4));
end

function rt = show_message(rt, message)
% at once, without arrows and numbers; the numbers come back with the next result
rt.text_time = -Inf;
texts.numbers = {};
texts.status = {message};
texts.hint = [];
rt.overlay = acquisition.realtime_overlay(rt.overlay, gui.retr('pivlab_axis'), [], texts);
end

function rt = cancel_job(rt)
if ~isempty(rt.job)
    if ~isstruct(rt.job) % Rust: the result is not read, the next start gives it up
        cancel(rt.job);
    end
    rt.job = [];
end
end

function rt = give_up(rt, message)
rt = cancel_job(rt);
rt.reader = []; % frees the kept frames
rt.failed = message;
disp(message)
rt = show_message(rt, message);
end

function rt = restart_camera(rt, vid)
% Synchronizer off, camera start, synchronizer on, as at the start of the PIV preview: the first frame is A.
rt = cancel_job(rt);
rt.history = [];
rt.average = [];
acquisition.control_simple_sync_serial(0, 0);
stop(vid);
flushdata(vid);
rt.reader = acquisition.realtime_read_pair([], rt.frame_rate);
start(vid);
pause(0.05)
if laser_wanted
    acquisition.control_simple_sync_serial(1, 0);
    if ~laser_wanted % Stop or the laser button were pressed meanwhile
        acquisition.control_simple_sync_serial(0, 0);
    end
end
end

function wanted = laser_wanted
wanted = isequal(gui.retr('laser_running'), 1) && ~isequal(gui.retr('cancel_capture'), 1);
end
