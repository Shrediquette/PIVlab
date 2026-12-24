function out = temporal_frames(res, operation, frames)
%TEMPORAL_FRAMES Result struct with temporal statistics, for pivlab.temporal and pivlab.turbulence.
%   operation  "mean", "sum" or "turbulence" (mean and the covariances of the fluctuations)
%   frames     [] = all frames that are no temporal statistics, a vector, or a cell array of vectors
res = take_user_edits(res);   % values changed by hand in res.u / res.v are used
n = size(res.px.u,3);
if isempty(frames)
    frames = {find(~res.isMean)'};
elseif ~iscell(frames)
    frames = {frames};
end
p = res.px;
has_w = isfield(p, 'w'); % stereo-PIV: w like u and v, as in the GUI
W = [];
if res.smoothed && ~isempty(p.u_smoothed)
    U = p.u_smoothed; V = p.v_smoothed;
    if has_w && ~isempty(p.w_smoothed)
        W = p.w_smoothed;
    elseif has_w
        W = p.w;
    end
else
    U = p.u; V = p.v;
    if has_w
        W = p.w;
    end
end
k = numel(frames);
sz = size(p.x);
uo = zeros([sz k], 'like', U); vo = uo; tvo = zeros([sz k]); wo = [];
if has_w
    wo = zeros([sz k], 'like', W);
end
covariances = cell(1,k);
labs = strings(k,1);
for r = 1:k
    sel = frames{r}(:)';
    if isempty(sel) || any(sel < 1 | sel > n | sel ~= round(sel))
        error('pivlab:temporal:frames','Frames must be between 1 and %d.', n);
    end
    if any(res.isMean(sel))
        error('pivlab:temporal:frames','The selection must not contain frames that are temporal statistics themselves.');
    end
    if operation == "turbulence" && numel(unique(sel)) < 2
        error('pivlab:turbulence:frames','Turbulence statistics need at least two different frames.');
    end
    w = [];
    if has_w
        w = W(:,:,sel);
    end
    [a, b, t, c, covariances{r}] = plot.temporal_stats(U(:,:,sel), V(:,:,sel), res.typevector(:,:,sel), operation, w);
    if has_w
        wo(:,:,r) = c;
    end
    uo(:,:,r) = a; vo(:,:,r) = b; tvo(:,:,r) = t;
    labs(r) = upper(operation) + " of frames " + frame_string(sel);
    if k > 1
        labs(r) = labs(r) + " #" + r;
    end
end
out = res;
out.px.u = uo; out.px.v = vo;
out.px.u_raw = uo; out.px.v_raw = vo;
out.px.u2 = []; out.px.v2 = [];
out.px.u_smoothed = []; out.px.v_smoothed = [];
out.px.uncertainty = [];
if has_w
    out.px.w = wo; out.px.w_raw = wo; out.px.w_smoothed = [];
end
if isfield(res, 'stereo') && ~isempty(res.stereo)
    out.stereo.residual = nan([sz k]); % no reconstruction residual for temporal statistics
    out.stereo.residual_raw = nan([sz k]);
end
out.px.covariances = covariances;   % turbulence statistics: one struct per frame (plot.turbulence_covariances)
out.typevector = tvo;
out.typevector_raw = tvo;
out.correlation_map = nan([sz k]);
out.smoothed = false;
out.derived = struct();
out.isMean = true(k,1);
out.frameLabels = labs;
out.statistic = operation;
if operation == "turbulence"
    out.statistic = "mean";   % the vectors are the mean velocity
end
out.sourcePairs = cellfun(@(f) res.pairs(f), frames, 'UniformOutput', false);
out.pairs = cellfun(@(f) res.pairs(f(1)), frames);
out = refresh_units(out);
end

function s = frame_string(sel)
if numel(sel) > 1 && all(diff(sel) == 1)
    s = sel(1) + ":" + sel(end);
elseif numel(sel) > 2 && all(diff(sel) == sel(2)-sel(1))
    s = sel(1) + ":" + (sel(2)-sel(1)) + ":" + sel(end);
else
    s = strjoin(string(sel), ",");
end
end
