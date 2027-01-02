function best = fewest_fast_workers(workers, speed)
%FEWEST_FAST_WORKERS The smallest number of workers that reaches 90 % of the highest speed with workers (see misc.speed_test)
%   More workers need more memory, for a small difference. Repeated measurements differ by about 5 %.
%   0 (no parallel processing) only if it is more than 10 % faster than every number of workers: with a similar speed, workers are
%   better, because they also do the other steps of an analysis at the same time, e.g. reading JPEG images.
parallel = workers > 0;
fastest = max(speed(parallel));
if ~any(parallel) || any(speed(~parallel) > 1.1 * fastest)
    best = 0;
else
    best = min(workers(parallel & speed >= 0.9 * fastest));
end
end
