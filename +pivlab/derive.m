function [res, map] = derive(res, quantity, opts)
%DERIVE Derived quantities: vorticity, velocity magnitude, divergence, Q criterion, ...
%   [res, map] = pivlab.derive(res, quantity) computes the quantity for all frames of res,
%   exactly like PIVlab's "Plot -> Derive parameters". map is H x W x N (N = frames), it is
%   also stored in res.derived.(quantity) so that pivlab.display can show it.
%
%   quantity    "vorticity"   (1/s)            "magnitude"  (velocity magnitude)
%               "u", "v"      (velocity components, optionally minus Subtract)
%               "divergence"  (1/s)            "qcriterion" (1/s^2)
%               "shear"       (shear rate)     "strain"     (simple strain rate)
%               "direction"   (degrees)        "lic"        (line integral convolution)
%               "correlation" (correlation coefficient)
%               "uncertainty" (needs pivlab.analyze(..., Uncertainty=true))
%               "w"           (stereo-PIV, pivlab.stereo: out-of-plane component)
%               Only for results of pivlab.turbulence (see there):
%               "tke", "turbulence_intensity", "reynolds_uv", "reynolds_uw", "reynolds_vw",
%               "stdev_u", "stdev_v", "stdev_w"
%   Units follow res.units (call pivlab.toMetric first for SI units).
%   Vorticity is dv/dx - du/dy, w is positive along z (x, y, z right-handed, see pivlab.toMetric).
%   Stereo-PIV: "magnitude" is the 3D magnitude sqrt(u^2 + v^2 + w^2), and the smoothing smooths w too
%   (res.px.w_smoothed), as in the GUI.
%
%   Name=value options
%   Smoothing          "none" (default) | "spatial" | "temporal" | "spatiotemporal"
%                      smooth the velocity field before computing the quantity. The smoothed
%                      field is also used by pivlab.display, pivlab.temporal and pivlab.turbulence.
%   SmoothingStrength  spatial smoothing parameter (smoothn, default 0.3)
%   TemporalWindow     temporal smoothing: number of neighbouring frames on each side. Values
%                      below 1 (e.g. 0.1 or 0.5) reduce the weight of the adjacent frames,
%                      0 = no temporal smoothing
%   Subtract           [u v] velocity subtracted for magnitude, u, v, direction and LIC
%                      (e.g. the mean flow, in the units of res)
%   LICSize            LIC: size of the longer side of the LIC image in pixels (default 1000)
%   ReferenceVelocity  "turbulence_intensity": reference velocity in the units of res (default: the
%                      magnitude of the local mean velocity)
%   Settings           settings struct (uses s.derive)
%
%   Example
%       [res, vort] = pivlab.derive(res, "vorticity");
%       mean_vorticity = mean(vort, 3, 'omitnan');
%
%   See also pivlab.temporal, pivlab.display
arguments
    res (1,1) struct
    quantity (1,1) string
    opts.Smoothing = []
    opts.SmoothingStrength = []
    opts.TemporalWindow = []
    opts.Subtract (1,:) double = [0 0]
    opts.LICSize (1,1) double = 1000
    opts.ReferenceVelocity double {mustBeScalarOrEmpty} = []
    opts.Settings struct = struct()
end
res = take_user_edits(res);   % values changed by hand in res.u / res.v are used
names = ["vorticity","magnitude","u","v","divergence","qcriterion","shear","strain","lic","direction","correlation","uncertainty","w"];
turbulence = plot.turbulence_quantities(true);
q = lower(quantity);
k = find(string({turbulence.name}) == q, 1);
if ~isempty(k)
    [res, map] = turbulence_maps(res, q, turbulence(k).id, opts.ReferenceVelocity);
    return
end
d = find(names == q, 1) + 1;   % PIVlab's "Display parameter" index (2...13)
if isempty(d)
    error('pivlab:derive:quantity','Unknown quantity "%s". Use one of: %s.', quantity, ...
        strjoin([names string({turbulence.name})], ', '));
end
subtract = opts.Subtract;
lic_size = opts.LICSize;
opts = rmfield(opts, {'Subtract','LICSize','ReferenceVelocity'});
[g, s] = resolve_options('derive', opts);
smoothing = lower(string(g.Smoothing));
if ~ismember(smoothing, ["none","spatial","temporal","spatiotemporal"])
    error('pivlab:derive:smoothing','Smoothing must be "none", "spatial", "temporal" or "spatiotemporal".');
end
S = g.SmoothingStrength;
if isnan(S) || S <= 0
    S = 0.2;
end
interp = s.filter.Interpolate;
p = res.px;
n = size(p.u,3);
has_w = isfield(p, 'w'); % stereo-PIV: w like u and v (plot.derivative_calc in the GUI)
if q == "w" && ~has_w
    error('pivlab:derive:notAvailable','w exists only for stereo-PIV results (pivlab.stereo).');
end

% velocity fields the quantities are computed from (pixel units)
U = cell(1,n); V = cell(1,n); W = {};
if has_w
    W = cell(1,n);
end
for i = 1:n
    u = p.u(:,:,i); v = p.v(:,:,i);
    w = [];
    if has_w
        w = p.w(:,:,i);
    end
    if interp
        [u, v, w] = plot.fill_missing(u, v, w);
    end
    U{i} = u; V{i} = v;
    if has_w
        W{i} = w;
    end
end
switch smoothing
    case "none"
        p.u_smoothed = []; p.v_smoothed = [];
        if has_w
            p.w_smoothed = [];
        end
        res.smoothed = false;
    case "spatial"
        for i = 1:n
            if has_w
                [U{i}, V{i}, W{i}] = plot.smooth_spatial(U{i}, V{i}, S, interp, W{i});
            else
                [U{i}, V{i}] = plot.smooth_spatial(U{i}, V{i}, S, interp);
            end
        end
    otherwise
        h = g.TemporalWindow;
        if ~isfinite(h) || h < 0
            h = 2;
        end
        [U, V, Ws] = plot.temporal_smooth_core(U, V, ~res.isMean', h, S, smoothing == "spatiotemporal", interp, W);
        if has_w
            W = Ws;
        end
        for i = find(res.isMean')
            U{i} = p.u(:,:,i); V{i} = p.v(:,:,i);
            if has_w
                W{i} = p.w(:,:,i);
            end
        end
end
if smoothing ~= "none"
    p.u_smoothed = cat(3, U{:});
    p.v_smoothed = cat(3, V{:});
    if has_w
        p.w_smoothed = cat(3, W{:});
    end
    res.smoothed = true;
end
res.px = p;

cal = res.calibration;
copt.subtr_u = subtract(1);
copt.subtr_v = subtract(2);
map = [];
for i = 1:n
    copt.correlation_map = res.correlation_map(:,:,i);
    if ~isempty(p.uncertainty)
        copt.uncertainty = p.uncertainty(:,:,i);
    end
    if has_w
        copt.w = W{i}; % 3D magnitude, w component
    end
    if d == 10
        sf = lic_size / max(size(U{i}));
        copt.lic = @(a,b) plot.LIC_core(a, b, sf);
    end
    m = plot.compute_derived(p.x, p.y, U{i}, V{i}, d, cal, copt);
    if isempty(m)
        error('pivlab:derive:notAvailable','%s is not available for these results.', quantity);
    end
    if isempty(map)
        map = zeros([size(m) n], 'like', m);
    end
    map(:,:,i) = m;
end
res.derived.(q) = map;
res.settings.derive = g;
res = refresh_units(res);
end

function [res, map] = turbulence_maps(res, q, id, reference)
% quantities of pivlab.turbulence, from the covariances of each frame (NaN for frames without them)
p = res.px;
n = size(p.u, 3);
map = nan([size(p.x) n]);
found = false;
for i = 1:n
    if ~isfield(p, 'covariances') || isempty(p.covariances{i})
        continue
    end
    mean_velocity = struct('u', p.u_raw(:,:,i), 'v', p.v_raw(:,:,i), 'w', []);
    if isfield(p, 'w')
        mean_velocity.w = p.w_raw(:,:,i);
    end
    m = plot.turbulence_map(p.covariances{i}, mean_velocity, id, res.calibration, reference);
    if isempty(m)
        error('pivlab:derive:notAvailable','%s exists only for stereo-PIV results (pivlab.stereo).', q);
    end
    map(:,:,i) = m;
    found = true;
end
if ~found
    error('pivlab:derive:notAvailable', ...
        '%s is a statistic of several frames: use t = pivlab.turbulence(res), then pivlab.derive(t, "%s").', q, q);
end
res.derived.(q) = map;
end
