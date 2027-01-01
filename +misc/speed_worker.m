function [pairs, time, vectors] = speed_worker(src, s, seconds)
%SPEED_WORKER One worker analyses image pairs for some seconds (misc.measure_speed).
%   pairs, time   analysed image pairs, and the time for them. seconds = 0: one pair
%   vectors       number of vectors of one image pair
if s.use_rust == 1 % the first pair is slower: not measured
    analyze(src, 1, s);
end
pairs = 0;
time = 0;
start = tic;
while pairs == 0 || time < seconds
    pairs = pairs + 1;
    vectors = analyze(src, mod(pairs, 4) + 1, s);
    time = toc(start);
end
end

function vectors = analyze(src, pair, s)
A = import.read_frame(src, 2*pair - 1, src.cam, src.background);
B = import.read_frame(src, 2*pair, src.cam, src.background);
r = piv.analyze_pair(A, B, [], s);
vectors = numel(r.u);
end
