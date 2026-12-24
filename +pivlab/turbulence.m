function out = turbulence(res, opts)
%TURBULENCE Turbulence statistics: standard deviation, TKE, Reynolds stresses, turbulence intensity.
%   t = pivlab.turbulence(res) calculates the statistics of the velocity fluctuations of all vector
%   fields. t is a result struct with one frame: its vectors (t.u, t.v) are the mean velocity, and the
%   statistics are colour maps that pivlab.derive and pivlab.display give:
%
%   "tke"                   turbulent kinetic energy 0.5*(u'u' + v'v'), stereo-PIV: + 0.5*w'w'
%   "turbulence_intensity"  in %: rms of the measured components / reference velocity
%   "reynolds_uv"           Reynolds shear stress, the mean of u'v' (without minus sign and density)
%   "reynolds_uw", "reynolds_vw"      stereo-PIV only
%   "stdev_u", "stdev_v"    standard deviation of the components
%   "stdev_w"               stereo-PIV only
%
%   Name=value options
%   Frames     frames to use, e.g. 1:100 (default: all frames). A cell array gives one frame per
%              cell, e.g. one per phase of a periodic flow: Frames={1:4:100, 2:4:100}
%
%   The covariances are stored in pixel units (t.px.covariances), so pivlab.toMetric can be called
%   before or after pivlab.turbulence. Smoothed velocities (pivlab.derive with Smoothing) are used if res
%   has them. Frames that are temporal statistics themselves are not used. Vectors with less than 25 %
%   valid measurements are NaN.
%
%   Example
%       t = pivlab.turbulence(res);
%       [t, uv] = pivlab.derive(t, "reynolds_uv");
%       pivlab.display(t, Overlay="reynolds_uv");
%
%   See also pivlab.temporal, pivlab.derive, pivlab.display
arguments
    res (1,1) struct
    opts.Frames = []
end
out = temporal_frames(res, "turbulence", opts.Frames);
end
