function out = temporal(res, operation, opts)
%TEMPORAL Temporal mean or sum of a series of vector fields.
%   m = pivlab.temporal(res, "mean") returns the mean of all vector fields as a new result
%   struct with one frame. It can be displayed, derived and saved like any other result.
%
%   operation  "mean" | "sum"
%   Standard deviation, turbulent kinetic energy, Reynolds shear stress and turbulence intensity:
%   pivlab.turbulence.
%   Stereo-PIV (pivlab.stereo): w is treated like u and v.
%
%   Name=value options
%   Frames     frames to use, e.g. 1:100 (default: all frames). A cell array produces one
%              statistics frame per cell, e.g. phase averages: Frames={1:4:100, 2:4:100}
%
%   Like in PIVlab, vectors that are masked in all frames stay masked, vectors that were
%   interpolated in more than 50 % of the frames are marked as interpolated (typevector 2),
%   and for the mean vectors with less than 25 % valid measurements are NaN.
%   Frames that are temporal statistics themselves are not used.
%
%   For a quick look, plain MATLAB works as well:
%       mean_u = mean(res.u, 3, 'omitnan');
%
%   Example
%       m = pivlab.temporal(res, "mean");
%       pivlab.display(m, Overlay="magnitude");
%
%   See also pivlab.turbulence, pivlab.derive, pivlab.display
arguments
    res (1,1) struct
    operation (1,1) string
    opts.Frames = []
end
if ismember(operation, ["std", "tke"])
    error('pivlab:temporal:operation', ...
        'Standard deviation and TKE are turbulence statistics: use t = pivlab.turbulence(res) and pivlab.derive(t, "tke").');
elseif ~ismember(operation, ["mean", "sum"])
    error('pivlab:temporal:operation', 'operation must be "mean" or "sum".');
end
out = temporal_frames(res, operation, opts.Frames);
end
