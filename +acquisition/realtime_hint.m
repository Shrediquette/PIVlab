function [history, hint] = realtime_hint(history, u, v, pulse_distance, limits)
%REALTIME_HINT Is the pulse distance suitable for the displacements? (PIV preview)
%   [history, hint] = acquisition.realtime_hint(history, u, v, pulse_distance, limits)
%   history         fastest flow of the last 5 updates ([] at the start)
%   u, v            displacement in pixels of the camera image (NaN = not valid)
%   pulse_distance  current pulse distance in us; [] = camera without synchronizer (webcam): no suggestion
%   limits          [shortest longest] possible pulse distance in us
%   hint            struct: state = 'reduce', 'ok', 'increase' or 'none', text, fastest (px), suggestion (us)
%
%   Fastest flow: 99th percentile, but at least the 5th largest displacement, so that single wrong vectors do not
%   matter. In regions with poor images, many wrong vectors pass the validation, but many others do not: only
%   vectors with at least 80 % valid vectors around them (5 x 5) count.
hint = struct('state', 'none', 'text', 'No pulse distance hint: too few reliable vectors', 'fastest', NaN, 'suggestion', NaN);
smallest_share = 0.4; % of the vectors must be reliable
if isempty(pulse_distance)
    hint.text = 'Too few reliable vectors';
    smallest_share = 0; % large parts of a webcam image have no structure
end
valid = ~isnan(u) & ~isnan(v);
share = conv2(double(valid), ones(5), 'same') ./ conv2(ones(size(valid)), ones(5), 'same');
reliable = valid & share >= 0.8;
if nnz(reliable) < 20 || nnz(reliable) < smallest_share * numel(valid)
    history = [];
    return
end
displacement = sort(hypot(double(u(reliable)), double(v(reliable))), 'descend');
history = [history, displacement(max(5, ceil(0.01 * numel(displacement))))];
history = history(max(1, end - 4) : end);
hint.fastest = median(history);
if isempty(pulse_distance)
    hint.state = 'ok';
    if hint.fastest > 8
        hint.state = 'reduce';
    elseif hint.fastest < 4
        hint.state = 'increase';
    end
    hint.text = sprintf('Fastest flow %.1f px (aim for 4 to 8 px)', hint.fastest);
    return
end
hint.suggestion = pulse_distance * 6 / max(hint.fastest, 0.1);
hint.suggestion = round(min(max(hint.suggestion, limits(1)), limits(2)), 2, 'significant');
hint.suggestion = min(max(hint.suggestion, limits(1)), limits(2)); % rounding can go over a limit
micro = char(181);
flow = sprintf('Fastest flow %.1f px: ', hint.fastest);
if hint.fastest > 8
    hint.state = 'reduce';
    hint.text = sprintf('%sreduce the pulse distance, e.g. %g %ss', flow, hint.suggestion, micro);
elseif hint.fastest >= 4
    hint.state = 'ok';
    hint.text = [flow 'pulse distance OK'];
else
    hint.state = 'increase';
    hint.text = sprintf('%spulse distance could be increased, e.g. %g %ss', flow, hint.suggestion, micro);
end
end
