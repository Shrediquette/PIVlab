function [history, average] = realtime_average(history, time, u, v)
%REALTIME_AVERAGE Numbers of the live displacement, averaged over the last second (PIV preview).
%   [history, average] = acquisition.realtime_average(history, time, u, v)
%   history   numbers of the image pairs of the last second ([] at the start)
%   time      time of this result in s
%   u, v      displacements of this image pair in pixels (NaN = not valid)
%   average   struct: u, v = [mean min max std], averaged over the image pairs; NaN = no image pair with enough vectors
averaging_time = 1; % s
smallest_number = 20; % image pairs with fewer valid vectors do not count
u = double(u(~isnan(u)));
v = double(v(~isnan(v)));
if ~isempty(history)
    history = history(history(:, 1) > time - averaging_time, :);
end
if numel(u) >= smallest_number
    history = [history; time, mean(u), min(u), max(u), std(u), mean(v), min(v), max(v), std(v)];
end
average.u = nan(1, 4);
average.v = nan(1, 4);
if ~isempty(history)
    average.u = mean(history(:, 2:5), 1);
    average.v = mean(history(:, 6:9), 1);
end
end
