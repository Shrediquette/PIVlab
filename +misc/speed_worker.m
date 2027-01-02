function [pairs, time, vectors] = speed_worker(src, s, seconds, min_pairs, update)
%SPEED_WORKER One worker analyses image pairs for some seconds (misc.measure_speed).
%   min_pairs     at least so many image pairs, also if it takes longer
%   update        only without parallel processing: the function of misc.measure_speed. It is called after every image pair, and
%                 the other work of the PIVlab window between two image pairs is done, too (see window_work)
%   pairs, time   analysed image pairs, and the time for them
%   vectors       number of vectors of one image pair
if s.use_rust == 1 % the first pair is slower: not measured
    analyze(src, 1, s);
end
pairs = 0;
time = 0;
cancelled = false;
start = tic;
while ~cancelled && (pairs < min_pairs || time < seconds)
    pairs = pairs + 1;
    pair = mod(pairs, 4) + 1;
    vectors = analyze(src, pair, s);
    if nargin > 4
        window_work(src, pair, s)
        cancelled = update();
    end
    time = toc(start);
end
end

function vectors = analyze(src, pair, s)
A = import.read_frame(src, 2*pair - 1, src.cam, src.background);
B = import.read_frame(src, 2*pair, src.cam, src.background);
r = piv.analyze_pair(A, B, [], s);
vectors = numel(r.u);
end

function window_work(src, pair, s)
% Without parallel processing, the PIVlab window does this for every image pair (piv.DCC_and_DFT_analyze_all), and only one
% processor core works. With parallel processing, it is not necessary.
if s.autolimit == 1 % the intensity limits in the window: preproc.Autolimit_Callback
    stretchlim(import.read_frame(src, 2*pair - 1, src.cam, src.background), [0.01 0.995]);
end
window = getappdata(0, 'hgui');
if ~isempty(window) && isgraphics(window) % no window: speed test on the command line
    piv.settings_from_gui(gui.gethand);
end
end
