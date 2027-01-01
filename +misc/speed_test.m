function results = speed_test(algorithm, workers)
%SPEED_TEST Speed of PIVlab on this computer: how many parallel workers, and how much faster are compiled Rust and the graphics card?
%   misc.speed_test              multipass FFT window deformation
%   misc.speed_test("lsm")       FFT + adaptive least squares matching
%   misc.speed_test("fft", [2 4 8])   only these numbers of workers
%   results = misc.speed_test(...)    struct: workers, versions, speed (vectors per second, one row per version),
%                                     pairs (image pairs per second), cancelled
% Analyses artificial image pairs (4 megapixels, windows of 64, 32 and 16 pixels) without parallel processing and with more
% and more workers, and shows a graph. Click a point of the graph to see the exact numbers. The button below the graph
% switches PIVlab to the recommended setting (see misc.speed_recommendation). Only one parallel pool is opened:
% with fewer workers, the others have nothing to do.
if nargin < 1
    algorithm = "fft";
end
[~, automatic] = misc.parallel_workers;
if nargin < 2
    workers = unique([2 4 8 16 32 64 automatic]);
    workers = workers(workers <= automatic); % more do not fit into the memory
end
if misc.has_toolbox('Parallel Computing Toolbox')
    workers = [0 workers];
else
    workers = 0;
end
versions = misc.speed_versions(algorithm);
speed = nan(numel(versions), numel(workers)); % vectors per second
pairs = speed; % image pairs per second
vectors = 0; % vectors of one image pair
cancelled = false;

%% expected duration of the steps in seconds, for the progress bar
duration = [12, 6, 2 * ones(1, numel(speed))]; % parallel pool, preparation, measurements
step = 1;
test_start = tic;
step_start = tic;

%% window
fig = figure('Name', 'PIVlab speed test', 'NumberTitle', 'off', 'MenuBar', 'none', 'ToolBar', 'figure', 'DockControls', 'off', ...
    'IntegerHandle', 'off', 'Units', 'pixels', 'Position', [0 0 720 540], 'Visible', 'off', 'Tag', 'speed_test', ...
    'CloseRequestFcn', @cancel_test);
movegui(fig, 'center')
ax = axes(fig, 'Units', 'normalized', 'Position', [0.15 0.28 0.81 0.63]);
hold(ax, 'on')
ax.Interactions = [dataTipInteraction, panInteraction, zoomInteraction]; % a click on a point shows its numbers
lines = gobjects(1, numel(versions));
markers = {'o', '^', 's', 'd'};
for k = 1:numel(versions)
    lines(k) = plot(ax, workers, speed(k, :), ['-' markers{k}], 'LineWidth', 2, 'MarkerSize', 7, 'DisplayName', versions{k});
    data_label(lines(k), pairs(k, :))
end
grid(ax, 'on')
set(ax, 'XTick', workers, 'XTickLabel', [{'off'}, compose('%d', workers(2:end))], 'XLim', [-0.5, max(workers) + 0.5], 'Box', 'on')
xlabel(ax, 'Number of workers (off: no parallel processing)')
ylabel(ax, 'Vectors per second (higher is better)')
ytickformat(ax, '%,.0f')
ax.YAxis.Exponent = 0;
legend(ax, 'Location', 'northoutside', 'NumColumns', 2)
status = uicontrol(fig, 'Style', 'text', 'Units', 'normalized', 'Position', [0.03 0.075 0.63 0.1], ...
    'HorizontalAlignment', 'left', 'String', '', 'Tag', 'speed_test_status');
bar_axes = axes(fig, 'Units', 'normalized', 'Position', [0.03 0.03 0.62 0.035], 'XLim', [0 1], 'YLim', [0 1], 'XTick', [], ...
    'YTick', [], 'Box', 'on', 'Toolbar', []);
progress_bar = rectangle(bar_axes, 'Position', [0 0 0 1], 'FaceColor', [0.2 0.6 0.3], 'EdgeColor', 'none', 'Tag', 'speed_test_progress');
button = uicontrol(fig, 'Style', 'pushbutton', 'Units', 'normalized', 'Position', [0.69 0.03 0.28 0.08], 'String', 'Cancel', ...
    'Callback', @cancel_test, 'Tag', 'speed_test_use');
set(fig, 'Visible', 'on')

%% test
pool_before = 0;
new_pool = false;
folder = tempname;
mkdir(folder)
failed = [];
try
    if numel(workers) > 1
        show('Opening the parallel pool...')
        pool_before = misc.pivparpool('size');
        new_pool = pool_before < max(workers);
        if new_pool
            misc.pivparpool('close')
            misc.pivparpool('open', max(workers))
        end
    end
    next_step
    measure
catch failed
end
rmdir(folder, 's')
if new_pool
    show('Closing the parallel pool...')
    misc.pivparpool('close')
    if pool_before > 0
        misc.pivparpool('open', pool_before)
    end
end
results = struct('workers', workers, 'versions', {versions}, 'speed', speed, 'pairs', pairs, 'cancelled', cancelled);
if cancelled
    delete(fig)
    return
end
set(fig, 'CloseRequestFcn', 'closereq')
delete(bar_axes)
set(button, 'String', 'Close', 'Callback', @close_window)
if ~isempty(failed)
    set(status, 'String', ['The test stopped: ' failed.message])
    disp(['-> Speed test: ' failed.message])
    return
end

%% result
best = misc.speed_recommendation(versions, workers, speed);
if best.workers == 0
    setting = 'without parallel processing';
    label = 'No parallel processing';
else
    setting = sprintf('with %d workers', best.workers);
    label = sprintf('Use %d workers in PIVlab', best.workers);
end
if ~best.card
    setting = [setting ' and without the graphics card'];
    label = 'Use this setting in PIVlab';
end
text = ['PIVlab works best ' setting ' on this computer.'];
already = best.card && misc.pivparpool('size') == best.workers && (best.workers == 0 || misc.parallel_workers == best.workers);
if already
    set(status, 'String', [text ' These are your current settings.'])
else
    set(status, 'String', text)
    set(button, 'String', label, 'Callback', {@use_setting, best, automatic, status})
end

    function measure
        show('Preparing the test...')
        small = misc.speed_images(folder, [400 400]);
        src = misc.speed_images(folder, [2000 2000]);
        vectors = misc.speed_vectors(src, misc.speed_settings(algorithm, versions{end}));
        for version = 1:numel(versions) % the first analysis of every worker is slower
            s = misc.speed_settings(algorithm, versions{version});
            misc.measure_speed(small, s, 0, 0);
            if max(workers) > 0
                misc.measure_speed(small, s, max(workers), 0, @update);
            end
            if update()
                return
            end
        end
        next_step
        for i = 1:numel(workers)
            for version = 1:numel(versions)
                if workers(i) == 0
                    show(sprintf('%s, no parallel processing', versions{version}))
                else
                    show(sprintf('%s, %d workers', versions{version}, workers(i)))
                end
                s = misc.speed_settings(algorithm, versions{version});
                pairs(version, i) = misc.measure_speed(src, s, workers(i), 1, @update);
                speed(version, i) = pairs(version, i) * vectors;
                if update()
                    return
                end
                set(lines(version), 'YData', speed(version, :))
                data_label(lines(version), pairs(version, :))
                next_step
            end
        end
    end

    function show(text)
        setappdata(fig, 'what', text)
        update();
    end

    function next_step
        step = step + 1;
        step_start = tic;
        update();
    end

    function stop = update
        % progress bar, remaining time and Cancel button. stop: true after Cancel
        done = sum(duration(1:step - 1));
        if step <= numel(duration)
            done = done + min(toc(step_start), 0.9 * duration(step));
        end
        fraction = done / sum(duration);
        remaining = sum(duration) - done;
        if step > 2 % now it is known how fast this computer is
            remaining = remaining * toc(test_start) / done;
        end
        set(progress_bar, 'Position', [0 0 fraction 1])
        if cancelled
            set(status, 'String', 'Cancelling...')
        else
            set(status, 'String', sprintf('%s\n%.0f %% done, about %d seconds left. Please do not use the computer during the test.', ...
                getappdata(fig, 'what'), 100 * fraction, 5 * ceil(remaining / 5)))
        end
        drawnow
        stop = cancelled;
    end

    function cancel_test(~, ~)
        cancelled = true;
        set(button, 'Enable', 'off', 'String', 'Cancelling...')
    end

    function close_window(~, ~)
        delete(fig)
    end
end

function data_label(line, pairs)
% text that appears after a click on a point
speed = strings(1, numel(pairs));
for k = 1:numel(pairs)
    speed(k) = with_commas(line.YData(k));
end
line.DataTipTemplate.DataTipRows = [dataTipTextRow(line.DisplayName, '')
    dataTipTextRow('Workers', 'XData')
    dataTipTextRow('Vectors per second', speed)
    dataTipTextRow('Image pairs per second', pairs, '%.1f')];
end

function text = with_commas(number)
text = regexprep(sprintf('%.0f', number), '\d(?=(\d{3})+$)', '$0,'); % 1234567: 1,234,567
end

function use_setting(button, ~, best, automatic, status)
% PIVlab works with the recommended setting from now on, also after the next start
set(button, 'Enable', 'off')
if best.workers == 0
    set(status, 'String', 'Closing the parallel pool...')
else
    set(status, 'String', sprintf('Opening the parallel pool with %d workers...', best.workers))
    if best.workers == automatic
        gui.set_preference('parallel_workers', []) % stays automatic
    else
        gui.set_preference('parallel_workers', best.workers)
    end
end
drawnow
window = ~isempty(getappdata(0, 'hgui')) && isgraphics(getappdata(0, 'hgui'));
if ~best.card
    gui.set_preference('always_processor', 1)
    if window
        handles = gui.gethand;
        set(handles.always_processor, 'Value', 1)
        gui.update_dependent_controls
    end
end
if misc.pivparpool('size') ~= best.workers || (window && gui.retr('parallel') ~= (best.workers > 0))
    if window
        gui.put('parallel', double(best.workers == 0)) % the callback switches to the other state
        misc.toggle_parallel_Callback
    else
        misc.pivparpool('close')
        if best.workers > 0
            misc.pivparpool('open', best.workers)
        end
    end
end
if ~isgraphics(status)
    return
end
if misc.pivparpool('size') ~= best.workers
    text = 'The parallel pool could not be opened.';
elseif best.workers == 0
    text = 'Parallel processing is off.';
else
    text = sprintf('Parallel processing is on: PIVlab uses %d workers now.', best.workers);
end
if ~best.card
    text = [text ' The graphics card is not used any more, you can change this in the Preferences.'];
end
set(status, 'String', text)
end
