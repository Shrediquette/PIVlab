function r = realtime_validate(r, correlation, empty, binning, min_correlation)
%REALTIME_VALIDATE Removes wrong vectors of the displacement in the PIV preview, result in pixels of the camera image.
%   r = acquisition.realtime_validate(r, correlation, empty, binning, min_correlation)
%   r             x, y, u, v and window of the calculation (pixels of the binned image)
%   correlation   correlation coefficient of every vector
%   empty         true: no structure in the images at this vector
%   Other inputs, and r after it: see acquisition.realtime_calculate
if ~all(isnan(r.u(:)))
    if min_correlation > 0 && numel(r.window) > 1 % the first pass moves the images: high coefficient = same structure
        correlation(isnan(correlation)) = 0; % no structure at all
        [r.u, r.v] = postproc.PIVlab_correlation_filter(r.u, r.v, min_correlation, correlation);
    end
    r.u(empty) = NaN;
    r.v(empty) = NaN;
    [r.u, r.v] = postproc.PIVlab_postproc('u', r.u, 'v', r.v, 'do_local_median', 1, 'neigh_thresh', 3);
end
r.valid = mean(~isnan(r.u(:)));
% pixels of the camera image; the first interrogation area starts at pixel 1 with every binning
r.x = (r.x - 1) * binning + 1;
r.y = (r.y - 1) * binning + 1;
r.u = r.u * binning;
r.v = r.v * binning;
r.binning = binning;
end
