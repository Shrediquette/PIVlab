function [offs,wts]=temporal_weights(h)
%TEMPORAL_WEIGHTS Frame offsets and weights of the temporal moving average.
%   [offs,wts]=plot.temporal_weights(h)
%   h      temporal window (frames on each side), >= 0, does not have to be an integer
%   offs   offsets of the frames that take part, e.g. [-1 0 1]
%   wts    their weights (not normalized): (h+1) - |offset|
%
% Triangular (Bartlett) weights. A fractional h gives the outermost frames less weight:
%   h = 0     1                    (no temporal smoothing)
%   h = 0.1   0.08  0.85  0.08
%   h = 0.5   0.20  0.60  0.20
%   h = 1     0.25  0.50  0.25
offs=-ceil(h):ceil(h);
wts=(h+1)-abs(offs);

end
