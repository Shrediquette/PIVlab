function best = speed_recommendation(versions, workers, speed)
%SPEED_RECOMMENDATION Best setting for this computer, from the results of misc.speed_test.
%   best   struct: version, workers, speed, and card: false if PIVlab should not use the graphics card, although it has one
% PIVlab uses the last version automatically. If it is the one on the graphics card, the same version on the processor is possible,
% too (preference "Never use the graphics card"). It is only recommended if it is more than 10 % faster.
number = numel(versions);
card = true;
on_processor = find(strcmp(versions, erase(versions{end}, ', graphics card')));
if on_processor ~= number && max(speed(on_processor, :)) > 1.1 * max(speed(number, :))
    number = on_processor;
    card = false;
end
best = struct('version', versions{number}, 'workers', misc.fewest_fast_workers(workers, speed(number, :)), 'card', card);
best.speed = speed(number, workers == best.workers);
end
