function r = live_result(job, min_correlation)
%LIVE_RESULT Result of the calculation that was started with piv_rust.live_start, [] = not ready.
%   r = piv_rust.live_result(job, min_correlation)
%   job: output of live_start. Same calculation and result as acquisition.realtime_calculate.
r = [];
[layers, on_card, duration] = piv_rust.rust_mex('live result');
if isempty(layers)
    return
end
r = struct('x', layers(:, :, 1), 'y', layers(:, :, 2), 'u', layers(:, :, 3), 'v', layers(:, :, 4), 'window', job.window);
r = acquisition.realtime_validate(r, layers(:, :, 5), layers(:, :, 6) == 1, job.binning, min_correlation);
r.use_gpu = on_card;
r.duration = duration;
end
