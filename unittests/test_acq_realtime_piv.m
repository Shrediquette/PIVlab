%% Tests of the live displacement in the PIV preview ("Displacement"), without hardware
%
% Calculation (known displacement), binning, pulse distance hint, order of the images (A / B) with lost and late
% frames, and the display in the PIV preview of the simulated OPTOcam 2/80 and 2/80 v2 (unittests/mocks_imaq). The
% simulated camera moves the particles by 3 px in x and 1 px in y from A to B: swapped images give -3 and -1.
%
% Run with:
%   runtests('unittests/test_acq_realtime_piv.m')

function tests = test_acq_realtime_piv
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
helper_setup_once(testCase);
testCase.TestData.Mocks = fullfile(testCase.TestData.Root, 'unittests', 'mocks_imaq');
addpath(testCase.TestData.Mocks); % in front of the Image Acquisition Toolbox
end

function teardownOnce(testCase)
imaqreset(); % the simulated cameras (still on the path)
rmpath(testCase.TestData.Mocks);
helper_teardown_once(testCase);
end

%% calculation

function test_known_displacement(testCase)
% all binnings, 8 and 12 bit, B brighter than A; positions and displacements in pixels of the camera image
for bits = [8 12]
    [A, B] = particle_pair(bits, 1.5);
    for binning = [1 2 4]
        r = acquisition.realtime_calculate(A, B, binning, 0, bits);
        name = sprintf('%d bit, binning %d', bits, binning);
        [u, v] = true_displacement(r.x, r.y);
        error_u = r.u - u;
        error_v = r.v - v;
        verifyGreaterThan(testCase, r.valid, 0.97, name);
        verifyLessThan(testCase, sqrt(mean(error_u(:).^2 + error_v(:).^2, 'omitnan')), 0.15 * binning, name);
        verifyLessThan(testCase, abs(mean(error_u(:), 'omitnan')), 0.06 * binning, name);
        verifyEqual(testCase, double(mean(r.x(1, [1 end]))), 641, 'AbsTol', 2, [name ': centred']);
    end
end
end

function test_positions_binned(testCase)
% a step in the displacement is found at the same place with and without binning
[A, B] = particle_pair(8, 1);
B(:, 641:end) = A(:, 641:end); % right half: no displacement
for binning = [1 2 4]
    r = acquisition.realtime_calculate(A, B, binning, 0, 8);
    profile = mean(r.u, 1, 'omitnan');
    edge = r.x(1, find(profile < 2.5, 1));
    verifyEqual(testCase, double(edge), 640, 'AbsTol', 20 * binning, sprintf('binning %d', binning));
end
end

function test_graphics_card_and_worker(testCase)
% the background worker gives the same result; with a graphics card, about the same as the processor
[A, B] = particle_pair(8, 1.2);
r = acquisition.realtime_calculate(A, B, 1, 0, 8);
f = parfeval(backgroundPool, @acquisition.realtime_calculate, 1, A, B, 1, 0, 8);
w = fetchOutputs(f);
verifyEqual(testCase, w.u, r.u, 'AbsTol', single(1e-3));
assumeTrue(testCase, piv.gpu_available, 'no graphics card');
f = parfeval(backgroundPool, @acquisition.realtime_calculate, 1, A, B, 1, 1, 8);
w = fetchOutputs(f);
verifyEqual(testCase, w.use_gpu, 1);
verifyLessThan(testCase, max(abs(w.u(:) - r.u(:))), 0.1);
end

function test_rust(testCase)
% same result as MATLAB on the processor, in the background
assumeTrue(testCase, piv_rust.available, 'Rust does not run on this computer');
for bits = [8 12]
    [A, B] = particle_pair(bits, 1.5);
    [C, D] = poor_pair;
    C = uint16(C) * 2^(bits - 8);
    D = uint16(D) * 2^(bits - 8);
    pairs = {A, B; C, D; A(1:641, 1:803), B(1:641, 1:803); A(1:96, 1:96), B(1:96, 1:96)};
    for k = 1:size(pairs, 1)
        for binning = [1 2 4]
            if k == 4 && binning > 2
                continue % too small
            end
            for min_correlation = [0 0.5]
                m = acquisition.realtime_calculate(pairs{k, 1}, pairs{k, 2}, binning, 0, bits, min_correlation);
                for use_gpu = 0:piv_rust.gpu_available
                    name = sprintf('%d bit, images %d, binning %d, card %d, %.1f', bits, k, binning, use_gpu, min_correlation);
                    r = rust_result(pairs{k, 1}, pairs{k, 2}, binning, use_gpu, bits, min_correlation);
                    verifyEqual(testCase, sort(fieldnames(r)), sort(fieldnames(m)), name);
                    verifyEqual(testCase, {r.x, r.y, r.window, r.binning, r.use_gpu}, {m.x, m.y, m.window, m.binning, use_gpu}, name);
                    difference = abs(r.u(:) - m.u(:));
                    verifyLessThan(testCase, abs(r.valid - m.valid), 0.02, name);
                    verifyLessThan(testCase, median(difference, 'omitnan'), 0.005 * binning, name);
                    verifyLessThan(testCase, mean(difference > 0.1 * binning), 0.01, name);
                end
            end
        end
    end
end
end

function test_rust_start_and_errors(testCase)
% start returns at once, a new start gives the old calculation up, wrong images give an error
assumeTrue(testCase, piv_rust.available, 'Rust does not run on this computer');
[A, B] = particle_pair(8, 1.2);
piv_rust.live_start(A, B, 1, 0, 8);
job = piv_rust.live_start(A, A, 1, 0, 8);
r = wait_for_rust(job, 0);
verifyEqual(testCase, double(median(r.u(:), 'omitnan')), 0, 'AbsTol', 0.01, 'result of the second pair');
verifyError(testCase, @() piv_rust.live_result(job, 0), 'PIVlab:rust_mex', 'nothing was started');
verifyError(testCase, @() piv_rust.live_start(A, B(1:end-1, :), 1, 0, 8), 'PIVlab:rust_mex');
verifyError(testCase, @() piv_rust.live_start(single(A), single(B), 1, 0, 8), 'PIVlab:rust_mex');
verifyError(testCase, @() piv_rust.live_start(A(1:20, 1:20), B(1:20, 1:20), 1, 0, 8), 'PIVlab:rust_mex');
end

function test_no_particles(testCase)
% dark images (laser off) and a very small region: no vectors, no error
A = zeros(300, 400, 'uint8');
r = acquisition.realtime_calculate(A, A, 1, 0, 8);
verifyEqual(testCase, r.valid, 0);
f = parfeval(backgroundPool, @acquisition.realtime_calculate, 1, uint8(3 * rand(300, 400)), uint8(3 * rand(300, 400)), 1, 0, 8);
w = fetchOutputs(f); % noise only
verifyEqual(testCase, size(w.u), size(w.x));
[A, B] = particle_pair(8, 1);
r = acquisition.realtime_calculate(A(1:96, 1:96), B(1:96, 1:96), 1, 0, 8);
verifyEqual(testCase, r.window, 32, 'small image: one pass');
end

%% binning

function test_binning(testCase)
sizes = [1216 1936; 2600 2600; 4512 4512; 5120 5120];
expected = [1 1 2 2; 2 2 4 4]; % Rust or graphics card; MATLAB on the processor
for k = 1:4
    for use_gpu = [1 0]
        b = acquisition.realtime_binning([], sizes(k, :), use_gpu);
        verifyEqual(testCase, b.value, expected(2 - use_gpu, k), sprintf('%d x %d, card %d', sizes(k, :), use_gpu));
    end
end
b = acquisition.realtime_binning([], [1216 1936], 1);
b = acquisition.realtime_binning(b, 0.3);
b = acquisition.realtime_binning(b, 0.1);
b = acquisition.realtime_binning(b, 0.3);
verifyEqual(testCase, b.value, 1, 'only two slow results in a row count');
b = acquisition.realtime_binning(b, 0.3);
verifyEqual(testCase, b.value, 2);
for i = 1:100
    b = acquisition.realtime_binning(b, 0.001);
end
verifyEqual(testCase, b.value, 2, 'binning 1 was too slow: never again');
b = acquisition.realtime_binning([], [5120 5120], 0);
for i = 1:9
    b = acquisition.realtime_binning(b, 0.01);
end
verifyEqual(testCase, b.value, 4);
b = acquisition.realtime_binning(b, 0.01);
verifyEqual(testCase, b.value, 2, 'ten fast results: less binning');
for i = 1:100
    b = acquisition.realtime_binning(b, 0.05);
end
verifyEqual(testCase, b.value, 2, 'not clearly faster');
end

%% pulse distance hint

function test_hint(testCase)
u = zeros(60, 80, 'single');
v = u;
[h, hint] = acquisition.realtime_hint([], u + 6, v, 500, [117 40000]);
verifyEqual(testCase, {hint.state, hint.fastest}, {'ok', 6});
verifyNumElements(testCase, h, 1);
[~, hint] = acquisition.realtime_hint([], u, v - 12, 500, [117 40000]);
verifyEqual(testCase, {hint.state, hint.suggestion}, {'reduce', 250});
[~, hint] = acquisition.realtime_hint([], u + 2, v, 333, [117 40000]);
verifyEqual(testCase, {hint.state, hint.suggestion}, {'increase', 1000}, 'two digits');
[~, hint] = acquisition.realtime_hint([], u + 15, v, 150, [117 40000]);
verifyEqual(testCase, hint.suggestion, 120, 'not below the shortest pulse distance');
% narrow jet in still water: 5 of 80 columns
jet = u;
jet(:, 40:44) = 10;
[~, hint] = acquisition.realtime_hint([], jet, v, 500, [117 40000]);
verifyEqual(testCase, {hint.state, hint.fastest}, {'reduce', 10}, 'the jet counts, not the mean');
% a few wrong vectors do not count
wrong = u + 5;
wrong([500 1000 1500 2000]) = 25;
[~, hint] = acquisition.realtime_hint([], wrong, v, 500, [117 40000]);
verifyEqual(testCase, hint.state, 'ok');
% median of the last 5 updates
h = [];
for fastest = [6 6 6 6 20 20]
    [h, hint] = acquisition.realtime_hint(h, u + fastest, v, 500, [117 40000]);
end
verifyEqual(testCase, {hint.state, numel(h)}, {'ok', 5});
[~, hint] = acquisition.realtime_hint(h, u + 20, v, 500, [117 40000]);
verifyEqual(testCase, hint.state, 'reduce');
% too few vectors
few = nan(60, 80, 'single');
few(1:4, 1:4) = 12;
[h, hint] = acquisition.realtime_hint(h, few, few, 500, [117 40000]);
verifyEqual(testCase, {hint.state, isempty(h)}, {'none', true});
end

function test_hint_poor_images(testCase)
% a third of the image without matching particles, resting reflections, few particles: the wrong vectors must
% not lead to "reduce the pulse distance" (true displacement up to 6.6 px)
[A, B] = poor_pair;
for binning = [1 2]
    r = acquisition.realtime_calculate(A, B, binning, 0, 8);
    [~, hint] = acquisition.realtime_hint([], r.u, r.v, 500, [117 40000]);
    verifyNotEqual(testCase, hint.state, 'reduce', sprintf('binning %d: %s', binning, hint.text));
end
end

%% order of the images

function test_order_camera_times(testCase)
order = acquisition.realtime_frame_order([], 100);
trigger = [1 2 3 5 6 9 10]; % 4, 7 and 8 are lost
[order, slot] = acquisition.realtime_frame_order(order, 1:3, zeros(3, 1), trigger(1:3)' / 100 + 7);
verifyEqual(testCase, slot, 1:3);
[order, slot] = acquisition.realtime_frame_order(order, 4:7, zeros(4, 1), trigger(4:7)' / 100 + 7);
verifyEqual(testCase, slot, trigger(4:7), 'lost frames: the order stays known');
verifyEqual(testCase, order.state, 'ok');
[order, slot] = acquisition.realtime_frame_order(order, 8, 0, 7.1345);
verifyEqual(testCase, {order.state, slot}, {'lost', NaN}, 'not a multiple of the trigger period');
order = acquisition.realtime_frame_order([], 100);
[order, slot] = acquisition.realtime_frame_order(order, 5:8, zeros(4, 1), (5:8)' / 100);
verifyEqual(testCase, {order.state, all(isnan(slot))}, {'lost', true}, 'frames were taken out before');
end

function test_order_arrival_times(testCase)
% no camera timestamps: recorded arrival times of a real camera (160 frames/s, delays up to 185 ms, nothing lost)
S = load('optocam_2_80_v2_arrival_times_160fps.mat');
times = S.host_t;
[state, wrong, unknown] = run_order(times, 1:numel(times), 160);
verifyEqual(testCase, {state, wrong}, {'ok', 0}, 'nothing lost: never a wrong order');
verifyLessThan(testCase, unknown, 0.2, 'share of the frames without a known order');
% frame 8000 lost: no wrong order afterwards, and the loss is found
trigger = [1:7999, 8001:numel(times)];
[state, wrong] = run_order(times(trigger), trigger, 160);
verifyEqual(testCase, {state, wrong}, {'lost', 0}, 'one frame lost');
% clock of the PC 0.05 % fast or slow
for drift = [-5e-4 5e-4]
    t = (0:30000)' / 160 * (1 + drift);
    [state, wrong] = run_order(t, 1:numel(t), 160);
    verifyEqual(testCase, {state, wrong}, {'ok', 0}, sprintf('drift %g', drift));
end
end

function [state, wrong, unknown] = run_order(times, trigger, frame_rate)
% frames in groups of 16 (10 updates/s); wrong: frames with a wrong A / B
order = acquisition.realtime_frame_order([], frame_rate);
wrong = 0;
unknown = 0;
for first = 1:16:numel(times) - 15
    k = first:first + 15;
    [order, slot] = acquisition.realtime_frame_order(order, k, times(k), []);
    known = ~isnan(slot);
    wrong = wrong + nnz(mod(slot(known), 2) ~= mod(trigger(k(known)), 2));
    unknown = unknown + nnz(~known) / numel(times);
end
state = order.state;
end

function test_read_pair(testCase)
% simulated camera: odd number of frames, pair over two calls, lost frame, incomplete frame
mock_imaq_setup(1, 25);
reg = getappdata(0, 'mock_imaq');
reg.drop{1} = [6 15];
setappdata(0, 'mock_imaq', reg);
vid = videoinput('gentl', 1, 'Mono8');
vid.ROIPosition = [0 0 320 240];
vid.FramesPerTrigger = Inf;
src = vid.Source;
src.TriggerMode = 'On';
src.ChunkModeActive = 'True';
triggerconfig(vid, 'hardware');
reader = acquisition.realtime_read_pair([], 25);
start(vid);
found = [];
timeout = tic;
while toc(timeout) < 1.2
    [reader, A, B] = acquisition.realtime_read_pair(reader, vid, true);
    if ~isempty(A)
        found(end + 1, :) = [double(A(1, 1)) double(B(1, 1))]; %#ok<AGROW>
    end
    pause(0.03)
end
stop(vid);
delete(vid);
verifyEqual(testCase, reader.order.state, 'ok');
verifyEqual(testCase, mod(found(:, 1), 2), ones(size(found, 1), 1), 'A = odd trigger');
verifyEqual(testCase, found(:, 2), found(:, 1) + 1, 'B = next trigger');
verifyTrue(testCase, all(diff(found(:, 1)) > 0), 'every pair once');
verifyFalse(testCase, any(ismember(found(:), [5 6 15 16])), 'pairs with a lost frame are not used');
verifyTrue(testCase, any(found(:, 1) > 16), 'continues after the lost frames');
end

function test_read_pair_incomplete(testCase)
% frame 12 was not transferred completely: the pair before it is used
mock_imaq_setup(1, 25);
reg = getappdata(0, 'mock_imaq');
reg.stale{1} = 12;
setappdata(0, 'mock_imaq', reg);
vid = videoinput('gentl', 1, 'Mono8');
vid.ROIPosition = [0 0 320 240];
vid.FramesPerTrigger = 12;
src = vid.Source;
src.TriggerMode = 'On';
triggerconfig(vid, 'hardware');
reader = acquisition.realtime_read_pair([], 25);
start(vid);
timeout = tic;
while vid.FramesAcquired < 12 && toc(timeout) < 5
    pause(0.02)
end
[~, A, B] = acquisition.realtime_read_pair(reader, vid, true);
delete(vid);
verifyEqual(testCase, double([A(1, 1) B(1, 1)]), [9 10]);
end

function test_poor_images_on_background_worker(testCase)
% dark images and images without common particles: no error on the background worker, no wrong vectors
rng(1)
P = uint8(255 * min(1, 3 * conv2(double(rand(480, 643) > 0.985), fspecial('gaussian', 7, 1), 'same')));
A = P(:, 4:end);
B = P(:, 1:end-3);
dark = zeros(480, 640, 'uint8');
part_A = A;
part_B = B;
part_A(:, 120:end) = 16; % constant dark area
part_B(:, 120:end) = 16;
narrow_A = A;
narrow_B = B;
narrow_A(:, 20:end) = 16;
narrow_B(:, 20:end) = 16;
noise_A = uint8(2 + 1.2 * randn(480, 640));
noise_B = uint8(2 + 1.2 * randn(480, 640));
pairs = {'noise', noise_A, noise_B; 'completely dark', dark, dark; 'mostly dark', part_A, part_B; ...
    'nearly everything dark', narrow_A, narrow_B; 'other image', A, rot90(A, 2)};
versions = {'MATLAB, processor', 'MATLAB, graphics card', 'Compiled Rust, processor', 'Compiled Rust, graphics card'};
possible = [true, piv.gpu_available, piv_rust.available, piv_rust.gpu_available];
for version = find(possible)
    use_gpu = double(version == 2 || version == 4);
    for k = 1:size(pairs, 1)
        for min_correlation = [0 0.5]
            name = sprintf('%s, %s, smallest correlation %.1f', pairs{k, 1}, versions{version}, min_correlation);
            if version <= 2
                job = parfeval(backgroundPool, @acquisition.realtime_calculate, 1, pairs{k, 2}, pairs{k, 3}, 1, use_gpu, 8, min_correlation);
                r = fetchOutputs(job);
                verifyEmpty(testCase, strfind(job.Diary, 'WARNING'), name);
            else
                r = rust_result(pairs{k, 2}, pairs{k, 3}, 1, use_gpu, 8, min_correlation);
            end
            if min_correlation > 0 && k == 3
                verifyEqual(testCase, double(median(r.u(r.x < 80), 'omitnan')), 3, 'AbsTol', 0.1, name);
            end
            if k == 3 || k == 4
                verifyEqual(testCase, nnz(~isnan(r.u(r.x > 150))), 0, [name ': vectors in the constant area']);
            elseif min_correlation > 0
                verifyLessThan(testCase, r.valid, 0.05, name);
            end
        end
    end
end
end

%% display

function test_arrows_cut_at_border(testCase)
% arrows that point out of the image on all four sides: the limits stay at the image, also with automatic limits
helper_start_pivlab();
target_axis = gui.retr('pivlab_axis');
imagesc(zeros(480, 640), 'Parent', target_axis);
axis(target_axis, 'image');
[r.x, r.y] = meshgrid(single(17:16:624), single(17:16:464));
r.u = 10 * sign(r.x - 320);
r.v = 10 * sign(r.y - 240);
overlay = [];
for i = 1:2 % new arrows, updated arrows
    overlay = acquisition.realtime_overlay(overlay, target_axis, r, []);
    overlay.arrows.UData = 5 * overlay.arrows.UData; % far over the border
    overlay.arrows.VData = 5 * overlay.arrows.VData;
    drawnow
    verifyEqual(testCase, [target_axis.XLim target_axis.YLim], [0.5 640.5 0.5 480.5]);
end
verifyEqual(testCase, [char(overlay.arrows.Clipping) ' ' char(target_axis.Clipping)], 'on on');
acquisition.realtime_overlay(overlay);
imagesc(zeros(200, 300), 'Parent', target_axis); % next image of another size
verifyEqual(testCase, [target_axis.XLim target_axis.YLim], [0.5 300.5 0.5 200.5], 'limits of the next image');
end

function test_arrow_length_as_in_pivlab(testCase)
% same arrows as the normal vector display, with the settings of "Modify plot appearance"
helper_start_pivlab();
h = gui.gethand;
f = figure('Visible', 'off');
testCase.addTeardown(@delete, f);
live = axes(f);
normal = axes(f);
[r.x, r.y] = meshgrid(single(17:16:624), single(17:16:464));
[r.u, r.v] = true_displacement(r.x, r.y);
r.u(5:9, 7:12) = NaN;
r.v(5:9, 7:12) = NaN;
o = struct('interp_color', [1 0 0], 'secondpeak_color', [0 0 1], 'uniform', false, 'power', false, 'power_factor', 1, 'vecwidth', 1, ...
    'masktransp', 100, 'ref_position', 'Off', 'calu', 1, 'calv', 1, 'subtr_u', 0, 'subtr_v', 0);
overlay = [];
settings = {0 '5' '1'; 0 '12' '1'; 0 '5' '2'; 1 '5' '1'; 1 '5' '2'}; % autoscale, vector scale, every nth vector
for k = 1:size(settings, 1)
    set(h.autoscale_vec, 'Value', settings{k, 1});
    set(h.vectorscale, 'String', settings{k, 2});
    set(h.nthvect, 'String', settings{k, 3});
    overlay = acquisition.realtime_overlay(overlay, live, r, []); % the settings act at the next update
    x = double(r.x);
    y = double(r.y);
    u = double(r.u);
    v = double(r.v);
    [skip, scale] = plot.scale_vector_display(h, x, y, u, v);
    q = plot.draw_vectors(normal, x, y, u, v, double(~isnan(u)), skip, scale, [0 1 0], o);
    shown = ~isnan(overlay.arrows.UData);
    name = strjoin(string(settings(k, :)), ', ');
    verifyEqual(testCase, [overlay.arrows.XData(shown) overlay.arrows.YData(shown) overlay.arrows.UData(shown) overlay.arrows.VData(shown)], ...
        [q.XData(:) q.YData(:) q.UData(:) q.VData(:)], 'AbsTol', 1e-9, name);
    cla(normal);
end
% no valid entries: defaults
set(h.autoscale_vec, 'Value', 0);
set(h.vectorscale, 'String', '');
set(h.nthvect, 'String', '');
overlay = acquisition.realtime_overlay(overlay, live, r, []);
verifyEqual(testCase, overlay.arrows.UData, 5 * double(r.u), 'AbsTol', 1e-9);
% still scene: tiny arrows
r.u = 0.02 * r.u;
r.v = 0.02 * r.v;
overlay = acquisition.realtime_overlay(overlay, live, r, []);
verifyLessThan(testCase, max(hypot(overlay.arrows.UData(:), overlay.arrows.VData(:))), 1);
% no valid vector, and many vectors
set(h.autoscale_vec, 'Value', 1);
r.u(:) = NaN;
r.v(:) = NaN;
overlay = acquisition.realtime_overlay(overlay, live, r, []);
[r.x, r.y] = meshgrid(single(17:16:4500), single(17:16:4500));
r.u = 0 * r.x + 3;
r.v = 0 * r.x;
overlay = acquisition.realtime_overlay(overlay, live, r, []);
verifyLessThanOrEqual(testCase, numel(overlay.arrows.UData), 2500);
spacing = overlay.arrows.XData(1, 2) - overlay.arrows.XData(1, 1);
verifyEqual(testCase, overlay.arrows.UData(1), sqrt(2) * spacing, 'RelTol', 0.02, 'autoscale for the drawn arrows');
end

function test_average(testCase)
% numbers: average over the image pairs of the last second, by time; pairs with few vectors do not count
u = ones(10, 'single');
u(1:4) = NaN;
[h, average] = acquisition.realtime_average([], 100, 2 * u, -u);
verifyEqual(testCase, [average.u average.v], [2 2 2 0 -1 -1 -1 0], 'start: the values that are there');
[h, average] = acquisition.realtime_average(h, 100.1, 4 * u, -3 * u);
verifyEqual(testCase, [average.u(1) average.v(1)], [3 -2]);
few = nan(10, 'single');
few(1:19) = 100;
[h, average] = acquisition.realtime_average(h, 100.9, few, few);
verifyEqual(testCase, average.u(1), 3, 'too few vectors');
[h, average] = acquisition.realtime_average(h, 101.05, 10 * u, u);
verifyEqual(testCase, average.u(1), 7, 'the first pair is older than 1 s');
[h, average] = acquisition.realtime_average(h, 105, few, few);
verifyEmpty(testCase, h);
verifyTrue(testCase, all(isnan([average.u average.v])));
end

function test_text_block(testCase)
% one block below the status text: it follows the size of the image on the screen, always
% fits into the image, and nothing overlaps
helper_start_pivlab();
f = figure('Visible', 'off');
testCase.addTeardown(@delete, f);
texts.numbers = {'u mean: +2.92 px', 'v mean: -0.88 px'};
texts.status = {'u: min -1.01, max +3.10, std 0.41 px', 'v: min -1.01, max +3.10, std 0.41 px', ...
    'Binning 1, interrogation area 64 + 32 px', '100 % valid, 6.8 updates/s (MATLAB, graphics card)'};
texts.hint = struct('state', 'ok', 'text', 'Fastest flow 3.2 px: pulse distance could be increased, e.g. 1000 us');
sizes = [640 480; 1936 1216; 400 1216; 1936 400; 1936 200];
for k = 1:size(sizes, 1)
    font = [0 0];
    for window = 1:2 % large and small window
        target_axis = axes(f, 'Units', 'pixels', 'Position', [10 10 [1200 900] / window]);
        imagesc(zeros(sizes(k, 2), sizes(k, 1)), 'Parent', target_axis);
        axis(target_axis, 'image');
        status_text = acquisition.status_text(target_axis, 'PIV preview');
        overlay = acquisition.realtime_overlay([], target_axis, [], texts);
        drawnow
        boxes = status_text.Extent; % x, y, width, height; image = 0 ... 1
        if strcmp(overlay.numbers.Visible, 'on')
            boxes = [boxes; overlay.numbers.Extent]; %#ok<AGROW>
        end
        if strcmp(overlay.status.Visible, 'on')
            boxes = [boxes; overlay.status.Extent]; %#ok<AGROW>
        end
        if strcmp(overlay.hint.Visible, 'on')
            boxes = [boxes; overlay.hint.Extent]; %#ok<AGROW>
        end
        name = sprintf('%d x %d, window %d', sizes(k, :), window);
        verifyGreaterThanOrEqual(testCase, min(boxes(:, 1:2), [], 'all'), 0, name);
        verifyLessThanOrEqual(testCase, max(boxes(:, 1:2) + boxes(:, 3:4), [], 'all'), 1, name);
        if size(boxes, 1) > 1
            verifyGreaterThanOrEqual(testCase, boxes(1:end-1, 2), boxes(2:end, 2) + boxes(2:end, 4), [name ': one below the other']);
        end
        font(window) = overlay.numbers.FontSize;
        if k <= 2
            verifySize(testCase, boxes, [4 4], 'usual image: everything is shown');
        end
        verifyNumElements(testCase, findobj(target_axis, 'Tag', 'overlay_box'), double(size(boxes, 1) > 1), [name ': one common box']);
        acquisition.realtime_overlay(overlay);
        verifyEmpty(testCase, findobj(target_axis, 'Tag', 'overlay_box'), 'only the status text is left: its own box');
        delete(target_axis);
    end
    if k <= 2
        verifyGreaterThan(testCase, font(1), font(2), 'large window: larger numbers');
    end
end
end

%% PIV preview

function test_preview_v2(testCase)
% ticked, unticked and ticked again while the camera runs; one trigger missed; Stop
start_preview_gui('v2', 1, 25);
reg = getappdata(0, 'mock_imaq');
reg.drop{1} = 8;
setappdata(0, 'mock_imaq', reg);
h = gui.gethand;
set(h.ac_realtime_PIV, 'Value', 1);
steps = {0, 'wait'; 1, 'look'; 0.1, 'untick'; 0.5, 'look'; 0.1, 'tick'; 0.1, 'wait'; 1, 'look'; 0.1, 'stop'};
seen = run_preview(steps);
verify_vectors(testCase, seen{1}, 'ticked before the start');
verifyEqual(testCase, [seen{2}.objects seen{2}.enabled], [0 1], 'unticked: everything removed');
verify_vectors(testCase, seen{3}, 'ticked again');
verifyEmpty(testCase, findall(getappdata(0, 'hgui'), '-regexp', 'Tag', '^realtime_piv'), 'removed after Stop');
end

function test_preview_2_80(testCase)
% OPTOcam 2/80 (no camera timestamps), ticked while running
start_preview_gui('basler', 1, 25);
seen = run_preview({1, 'look'; 0.1, 'tick'; 0.1, 'wait'; 1, 'look'; 0.1, 'stop'});
verifyEqual(testCase, seen{1}.objects, 0, 'not ticked: nothing');
verify_vectors(testCase, seen{2}, 'ticked while running');
end

function test_preview_laser_off_on(testCase)
% laser button during the preview: no vectors without laser, then again the right direction
start_preview_gui('v2', 1, 25);
h = gui.gethand;
set(h.ac_realtime_PIV, 'Value', 1);
seen = run_preview({0, 'wait'; 1, 'look'; 0.1, 'laser_off'; 0.5, 'look'; 0.1, 'laser_on'; 0.1, 'wait'; 1, 'look'; 0.1, 'stop'});
verify_vectors(testCase, seen{1}, 'before');
verifyEqual(testCase, seen{2}.arrows, 0, 'laser off');
verifySubstring(testCase, seen{2}.text, 'laser is off');
verifyEmpty(testCase, seen{2}.numbers, 'laser off');
verify_vectors(testCase, seen{3}, 'laser on again');
end

function test_preview_error(testCase)
% an error in the calculation: one message, the camera image goes on
start_preview_gui('v2', 1, 25);
gui.put('ac_ROI_general', [1 1 128 24]); % too small for the calculation
h = gui.gethand;
set(h.ac_realtime_PIV, 'Value', 1);
seen = run_preview({2, 'look'; 0.5, 'look'; 0.1, 'stop'});
verifySubstring(testCase, seen{1}.text, 'Displacement stopped');
verifySubstring(testCase, seen{1}.text, 'too small', 'the message names the reason');
verifyEqual(testCase, seen{1}.arrows, 0);
verifyGreaterThan(testCase, seen{2}.frames_drawn, seen{1}.frames_drawn, 'the camera runs');
end

function test_webcam_preview(testCase)
% webcam: ticked while running, camera without new images, unticked, Stop
start_webcam_gui(testCase);
seen = run_preview({1, 'look'; 0.1, 'tick'; 0.1, 'wait'; 1.5, 'look'; 0.1, 'freeze'; 1, 'look'; 0.1, 'look'; 0.1, 'unfreeze'; 0.1, 'untick'; 0.5, 'look'; 0.1, 'stop'});
verifyEqual(testCase, [seen{1}.objects seen{1}.enabled], [0 1], 'not ticked: nothing');
verifyGreaterThan(testCase, seen{2}.arrows, 300);
verifyEqual(testCase, means_in_text(seen{2}), [3; 1], 'AbsTol', 0.2);
verifyEqual(testCase, seen{2}.hint, 'Fastest flow 3.2 px (aim for 4 to 8 px)');
verifyLessThan(testCase, seen{2}.last_column, 440, 'no arrows on the plain wall (structure ends at column 400)');
fprintf('webcam: %s | %s\n', seen{2}.numbers, seen{2}.text);
verifyEqual(testCase, seen{3}.text, seen{4}.text, 'no new images: no new results');
target_axis = gui.retr('pivlab_axis');
verifyEqual(testCase, [target_axis.XLim target_axis.YLim], [0.5 640.5 0.5 480.5], 'the axes show the image only');
verifyEqual(testCase, seen{5}.objects, 0, 'unticked: everything removed');
verifyEmpty(testCase, findall(getappdata(0, 'hgui'), '-regexp', 'Tag', '^realtime_piv'), 'removed after Stop');
end

function test_webcam_dark(testCase)
% mostly dark image, then bright again: the display goes on
start_webcam_gui(testCase);
seen = run_preview({0.5, 'dark'; 0.1, 'tick'; 0.1, 'wait'; 2, 'look'; 0.1, 'bright'; 2, 'look'; 0.1, 'stop'});
verifyEqual(testCase, seen{1}.objects, 4);
verifyEmpty(testCase, strfind(seen{1}.text, 'stopped'), seen{1}.text);
verifyLessThanOrEqual(testCase, seen{1}.last_column, 140, 'no arrows in the dark area');
verifyGreaterThan(testCase, seen{2}.arrows, 300, 'arrows are back');
verifyEqual(testCase, means_in_text(seen{2}), [3; 1], 'AbsTol', 0.2);
end

function test_webcam_recording(testCase)
% "Save" on: no displacement, images A and B are written as before
h = start_webcam_gui(testCase);
folder = tempname;
mkdir(folder);
set(h.ac_project, 'String', folder);
set(h.ac_realtime_PIV, 'Value', 1);
acquisition.realtime_piv_Callback(h.ac_realtime_PIV);
set(h.ac_pivcapture_save, 'Value', 1);
set(h.ac_imgamount, 'String', '3');
acquisition.piv_capture_Callback;
verifyEqual(testCase, gui.retr('realtime_piv_enabled'), 0);
verifyNumElements(testCase, dir(fullfile(folder, 'PIVlab_*_A.tif')), 3);
verifyNumElements(testCase, dir(fullfile(folder, 'PIVlab_*_B.tif')), 3);
rmdir(folder, 's');
end

function test_which_version_calculates(testCase)
% Rust, then MATLAB on the graphics card, then MATLAB on the processor; the live image shows which one
start_webcam_gui(testCase);
gui.set_preference('always_processor', 0); % 1 in all other tests
testCase.addTeardown(@gui.set_preference, 'always_processor', 1);
[A, B] = particle_pair(8, 1.2);
target_axis = gui.retr('pivlab_axis');
imagesc(A, 'Parent', target_axis);
axis(target_axis, 'image');
rt = acquisition.realtime_piv([], {A, B}, 8, true);
testCase.addTeardown(@acquisition.realtime_piv, rt, {A, B}, 8, false);
matlab_version = 'MATLAB, processor';
if piv.gpu_available
    matlab_version = 'MATLAB, graphics card';
end
if piv_rust.available
    rust_version = 'Compiled Rust, processor';
    if piv_rust.gpu_available
        rust_version = 'Compiled Rust, graphics card';
    end
    [rt, shown] = run_until_text(rt, A, B);
    verifySubstring(testCase, shown, rust_version);
    rt.use_gpu = 0;
    [rt, shown] = run_until_text(rt, A, B);
    verifySubstring(testCase, shown, 'Compiled Rust, processor');
    % Rust fails: the result of a calculation that was not started
    while ~isempty(rt.job)
        rt = acquisition.realtime_piv(rt, {A, A}, 8, true); % equal images: nothing new is started
    end
    rt.job = struct('binning', 1, 'window', 32);
end
[rt, shown] = run_until_text(rt, A, B);
verifySubstring(testCase, shown, matlab_version);
verifyFalse(testCase, rt.use_rust);
rt.use_gpu = 0;
[rt, shown] = run_until_text(rt, A, B);
verifySubstring(testCase, shown, 'MATLAB, processor');
verifyEmpty(testCase, rt.failed);
end

function [rt, shown] = run_until_text(rt, A, B)
% new results for 1.5 s, then the text in the live image (a new text appears twice per second)
started = tic;
rt.result_times = [];
while (toc(started) < 1.5 || numel(rt.result_times) < 3) && toc(started) < 30
    rt = acquisition.realtime_piv(rt, {A, B}, 8, true);
    drawnow
    pause(0.02)
end
text_object = findall(getappdata(0, 'hgui'), 'Tag', 'realtime_piv_status');
shown = strjoin(cellstr(text_object(1).String), ' | ');
fprintf('%s\n', shown);
end

function test_hint_without_synchronizer(testCase)
% webcam: no pulse distance is suggested, also with few vectors in the image
u = nan(29, 39, 'single');
u(5:14, 5:14) = 10;
[h, hint] = acquisition.realtime_hint([], u, 0 * u, [], []);
verifyEqual(testCase, {hint.state, hint.text}, {'reduce', 'Fastest flow 10.0 px (aim for 4 to 8 px)'});
verifyEqual(testCase, h, 10);
[~, hint] = acquisition.realtime_hint([], nan(29, 39), nan(29, 39), [], []);
verifyEqual(testCase, {hint.state, hint.text}, {'none', 'Too few reliable vectors'});
end

function test_not_supported(testCase)
% two cameras: not available, with a short text; recording: unticked
h = start_preview_gui('v2', 2, 25);
set(h.ac_stereo, 'Value', 1);
setappdata(0, 'PIVlabTestLastMessage', []);
set(h.ac_realtime_PIV, 'Value', 1);
acquisition.realtime_piv_Callback(h.ac_realtime_PIV);
verifyEqual(testCase, {get(h.ac_realtime_PIV, 'Value'), gui.retr('realtime_piv_enabled')}, {0, 0});
msg = getappdata(0, 'PIVlabTestLastMessage');
verifySubstring(testCase, msg.message, 'one camera');
set(h.ac_stereo, 'Value', 0);
set(h.ac_enable_ext_trigger, 'Value', 1);
sync_type = gui.retr('sync_type');
gui.put('sync_type', 'xmSync');
[supported, reason] = acquisition.realtime_supported;
verifyFalse(testCase, supported);
verifySubstring(testCase, reason, 'internal trigger');
set(h.ac_enable_ext_trigger, 'Value', 0);
gui.put('sync_type', sync_type);
set(h.ac_realtime_PIV, 'Value', 1);
acquisition.realtime_piv_Callback(h.ac_realtime_PIV);
verifyEqual(testCase, gui.retr('realtime_piv_enabled'), 1);
acquisition.set_capture_overlay_controls('piv_record');
verifyEqual(testCase, {get(h.ac_realtime_PIV, 'Value'), gui.retr('realtime_piv_enabled')}, {0, 0}, 'recording');
gui.put('camera_type', 'OPTRONIS');
acquisition.set_capture_overlay_controls('piv_preview');
verifyEqual(testCase, get(h.ac_realtime_PIV, 'Enable'), 'off', 'other camera');
end

% -------------------------------------------------------------------------

function r = rust_result(A, B, binning, use_gpu, bits, min_correlation)
job = piv_rust.live_start(A, B, binning, use_gpu, bits);
r = wait_for_rust(job, min_correlation);
end

function r = wait_for_rust(job, min_correlation)
r = [];
started = tic;
while isempty(r) && toc(started) < 20
    r = piv_rust.live_result(job, min_correlation);
    pause(0.001)
end
end

function verify_vectors(testCase, seen, name)
name = [name ' (' seen.numbers ' | ' seen.text ')'];
verifyGreaterThan(testCase, seen.arrows, 100, name);
verifyGreaterThan(testCase, seen.direction(1), 0, [name ': u']);
verifyGreaterThan(testCase, seen.direction(2), 0, [name ': v']);
verifyEqual(testCase, means_in_text(seen), [3; 1], 'AbsTol', 0.1, name);
verifySubstring(testCase, seen.hint, 'could be increased', name);
end

function means = means_in_text(seen)
means = sscanf(seen.numbers, 'u mean: %f px | v mean: %f px');
end

function seen = run_preview(steps)
% runs the PIV preview; steps: delay in s and action, done by a hidden timer while the capture loop runs
setappdata(0, 'realtime_test', struct('steps', {steps}, 'next', 1, 'seen', {{}}, 'last', tic));
t = timer('ObjectVisibility', 'off', 'ExecutionMode', 'fixedSpacing', 'Period', 0.05, 'TimerFcn', @do_step, 'Tag', 'realtime_test_timer');
start(t);
acquisition.piv_capture_Callback;
stop(t);
delete(t);
S = getappdata(0, 'realtime_test');
seen = S.seen;
rmappdata(0, 'realtime_test');
end

function do_step(~, ~)
S = getappdata(0, 'realtime_test');
hgui = getappdata(0, 'hgui');
img = findobj(gui.retr('pivlab_axis'), 'Type', 'image');
if strcmp(gui.retr('camera_type'), 'webcam')
    running = ~isempty(getappdata(hgui, 'image_handle_webcam'));
else
    running = ~isempty(img) && ~isempty(getappdata(img(1), 'frames_drawn'));
end
if S.next > size(S.steps, 1) || ~running % the preview does not run yet
    S.last = tic;
    setappdata(0, 'realtime_test', S);
    return
end
if toc(S.last) < S.steps{S.next, 1}
    return
end
h = gui.gethand;
switch S.steps{S.next, 2}
    case 'wait' % for the first arrows: the start of the graphics card can take several seconds
        arrows = findall(hgui, 'Tag', 'realtime_piv_arrows');
        if (isempty(arrows) || strcmp(arrows(1).Visible, 'off')) && toc(S.last) < 20
            return
        end
        fprintf('first arrows after %.1f s\n', toc(S.last));
    case {'tick', 'untick'}
        set(h.ac_realtime_PIV, 'Value', double(strcmp(S.steps{S.next, 2}, 'tick')));
        acquisition.realtime_piv_Callback(h.ac_realtime_PIV);
    case 'laser_off'
        gui.put('laser_running', 0);
    case 'laser_on'
        gui.put('laser_running', 1);
    case 'stop'
        gui.put('cancel_capture', 1);
    case {'dark', 'bright'}
        W = getappdata(0, 'mock_webcam');
        W.dark = strcmp(S.steps{S.next, 2}, 'dark');
        setappdata(0, 'mock_webcam', W);
    case {'freeze', 'unfreeze'} % webcam delivers no new images
        W = getappdata(0, 'mock_webcam');
        W.frozen = strcmp(S.steps{S.next, 2}, 'freeze');
        setappdata(0, 'mock_webcam', W);
    case 'look'
        objects = findall(hgui, '-regexp', 'Tag', '^realtime_piv');
        r = struct('objects', numel(objects), 'enabled', strcmp(get(h.ac_realtime_PIV, 'Enable'), 'on'), 'arrows', 0, 'direction', [0 0], ...
            'numbers', '', 'text', '', 'hint', '', 'frames_drawn', getappdata(img(1), 'frames_drawn'), 'last_column', 0);
        for k = 1:numel(objects)
            if isa(objects(k), 'matlab.graphics.chart.primitive.Quiver')
                if strcmp(objects(k).Visible, 'on')
                    r.arrows = nnz(~isnan(objects(k).UData));
                    r.last_column = max(objects(k).XData(~isnan(objects(k).UData)));
                    r.direction = [median(objects(k).UData(:), 'omitnan') median(objects(k).VData(:), 'omitnan')];
                end
            elseif strcmp(objects(k).Tag, 'realtime_piv_hint')
                r.hint = objects(k).String;
            elseif strcmp(objects(k).Tag, 'realtime_piv_status')
                r.text = strjoin(cellstr(objects(k).String), ' | ');
            elseif strcmp(objects(k).Visible, 'on')
                r.numbers = strjoin(cellstr(objects(k).String), ' | ');
            end
        end
        S.seen{end + 1} = r;
end
S.next = S.next + 1;
S.last = tic;
setappdata(0, 'realtime_test', S);
end

function h = start_preview_gui(model, n_connected, frame_rate)
% PIVlab with a simulated camera, ROI 640 x 480, "Save" off
mock_imaq_setup(n_connected, frame_rate);
if strcmp(model, 'v2')
    reg = getappdata(0, 'mock_imaq');
    for k = 1:n_connected
        reg.devices(k).model = 'BF3-5M-0024BG'; % DeviceModelName of the 2/80 v2
    end
    setappdata(0, 'mock_imaq', reg);
end
helper_start_pivlab();
h = gui.gethand;
set(h.ac_config, 'Value', find(strcmp(h.ac_config.String, 'PIVlab LD-PS + OPTOcam')));
acquisition.select_capture_config_Callback(h.ac_config);
set(h.ac_fps, 'Value', find(strcmp(h.ac_fps.String, int2str(frame_rate))));
set(h.ac_interpuls, 'String', '500');
set(h.ac_pivcapture_save, 'Value', 0);
gui.put('ac_ROI_general', [1 1 640 480]);
end

function h = start_webcam_gui(testCase)
% PIVlab with the simulated webcam (unittests/mocks_webcam), "Save" off
mocks = fullfile(testCase.TestData.Root, 'unittests', 'mocks_webcam');
helper_start_pivlab();
addpath(mocks);
testCase.addTeardown(@rmpath, mocks);
assertEqual(testCase, fileparts(which('webcam')), mocks, 'never switch on a real webcam in a test');
h = gui.gethand;
set(h.ac_config, 'Value', find(strcmp(h.ac_config.String, 'Webcam demo (no synchronizer)')));
acquisition.select_capture_config_Callback(h.ac_config);
set(h.ac_pivcapture_save, 'Value', 0);
end

function [u, v] = true_displacement(x, y)
u = 5 + 1.5 * sin(2*pi * y / 1000);
v = sin(2*pi * x / 1000);
end

function [A, B] = particle_pair(bits, brighter)
% 1280 x 960, particles of 3 px, uneven light, B brighter than A
rng(1)
w = 1280;
h = 960;
n = round(0.03 * w * h);
x = rand(n, 1) * w;
y = rand(n, 1) * h;
[u, v] = true_displacement(x, y);
light = 0.4 + 0.6 * sin(pi * (1:h)' / h);
A = 8 + 100 * light .* render(x - u/2, y - v/2, w, h) + 2 * randn(h, w);
B = 8 + 100 * brighter * light .* render(x + u/2, y + v/2, w, h) + 2 * randn(h, w);
if bits == 8
    A = uint8(A);
    B = uint8(B);
else
    A = uint16(min(16 * A, 4095));
    B = uint16(min(16 * B, 4095));
end
end

function [A, B] = poor_pair
rng(2)
w = 1280;
h = 960;
n = round(0.012 * w * h);
x = rand(n, 1) * w;
y = rand(n, 1) * h;
[u, v] = true_displacement(x, y);
A = 40 * render(x - u/2, y - v/2, w, h);
B = 40 * render(x + u/2, y + v/2, w, h);
other = 40 * render(rand(n, 1) * w, rand(n, 1) * h, w, h);
region = imgaussfilt(randn(h, w), 40);
region = region > 0.4 * std(region(:));
B(region) = other(region); % no matching particles
still = imgaussfilt(rand(h, w), 12);
still = 100 * ((still - min(still(:))) / (max(still(:)) - min(still(:)))).^3 + 60 * (imgaussfilt(double(rand(h, w) > 0.9995), 2) > 0.02);
A = uint8(8 + A + still + 2 * randn(h, w));
B = uint8(8 + B + still + 2 * randn(h, w));
end

function I = render(x, y, w, h)
I = zeros(h, w);
for dx = -4:4
    for dy = -4:4
        px = round(x) + dx;
        py = round(y) + dy;
        ok = px >= 1 & px <= w & py >= 1 & py <= h;
        value = exp(-8 * ((px - x).^2 + (py - y).^2) / 9);
        I = I + accumarray([py(ok) px(ok)], value(ok), [h w]);
    end
end
end
