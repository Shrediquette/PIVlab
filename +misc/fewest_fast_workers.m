function best = fewest_fast_workers(workers, speed)
%FEWEST_FAST_WORKERS The smallest number of workers that reaches 90 % of the highest speed (see misc.speed_test)
%   More workers need more memory, for a small difference. Repeated measurements differ by about 5 %.
best = min(workers(speed >= 0.9 * max(speed)));
end
