function open_pool = ask_parallel_pool
%ASK_PARALLEL_POOL Question at the start of PIVlab: open a parallel pool, and with how many workers?
%   open_pool = misc.ask_parallel_pool
% The number of workers is remembered (preference 'parallel_workers', see misc.parallel_workers). The
% automatic number is not stored: it stays automatic.
open_pool = false;
if isequal(getappdata(0, 'PIVlabTestMode'), true)
    return % no questions
end
[workers, automatic, cores] = misc.parallel_workers;
width = 430;
height = 200;
fig = figure('Units', 'pixels', 'Position', [0 0 width height], 'MenuBar', 'none', 'ToolBar', 'none', ...
    'NumberTitle', 'off', 'Name', 'Open parallel pool?', 'Resize', 'off', 'WindowStyle', 'modal', ...
    'IntegerHandle', 'off', 'Visible', 'off', 'CloseRequestFcn', @answer_no, 'Tag', 'parallel_pool_dialog');
hgui = getappdata(0, 'hgui');
main = getpixelposition(hgui);
set(fig, 'Position', [main(1) + (main(3) - width) / 2, main(2) + (main(4) - height) / 2, width, height])
movegui(fig, 'onscreen')
uicontrol(fig, 'Style', 'text', 'Position', [20 118 390 70], 'HorizontalAlignment', 'left', 'String', ...
    {'PIVlab can be run with parallel computing.', '', '- Recommended when processing multiple images.', ...
    '- Not required when acquiring images or processing mp4 and avi files.'});
uicontrol(fig, 'Style', 'text', 'String', 'Number of workers:', 'Position', [20 82 120 18], 'HorizontalAlignment', 'left');
workers_edit = uicontrol(fig, 'Style', 'edit', 'String', int2str(workers), 'Position', [145 80 50 24], ...
    'Callback', @check_number, 'Tag', 'parallel_workers', 'TooltipString', ...
    sprintf('2 to %d. More workers need more memory (about 1 GB each, more for large images) and are not always faster.', cores));
uicontrol(fig, 'Style', 'text', 'String', sprintf('(recommended: %d)', automatic), 'Position', [205 82 205 18], ...
    'HorizontalAlignment', 'left');
uicontrol(fig, 'Style', 'text', 'String', 'Open parallel pool?', 'Position', [20 50 200 18], 'HorizontalAlignment', 'left');
uicontrol(fig, 'Style', 'pushbutton', 'String', 'Yes', 'Position', [230 12 85 30], 'Callback', @answer_yes, ...
    'Tag', 'parallel_pool_yes');
no_button = uicontrol(fig, 'Style', 'pushbutton', 'String', 'No', 'Position', [325 12 85 30], 'Callback', @answer_no, ...
    'Tag', 'parallel_pool_no');
set(fig, 'Visible', 'on')
uicontrol(no_button) % default button, as before
uiwait(fig)
if isgraphics(hgui)
    figure(hgui) % focus back to the PIVlab window
end

    function check_number(~, ~)
        number = round(str2double(get(workers_edit, 'String')));
        if ~isfinite(number)
            number = automatic;
        end
        set(workers_edit, 'String', int2str(min(max(2, number), cores)))
    end

    function answer_yes(~, ~)
        check_number
        number = str2double(get(workers_edit, 'String'));
        if number == automatic
            number = [];
        end
        gui.set_preference('parallel_workers', number)
        open_pool = true;
        delete(fig) % ends uiwait
    end

    function answer_no(~, ~)
        delete(fig) % ends uiwait
    end
end
