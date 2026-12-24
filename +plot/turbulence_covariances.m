function C = turbulence_covariances(U, V, too_few, W)
%TURBULENCE_COVARIANCES Variances and covariances of the velocity fluctuations of a vector field series.
%   C = plot.turbulence_covariances(U, V, too_few, W)
%   U, V, W  H x W x N displacements of the selected frames (px per frame, image coordinates); W = [] in 2D
%   too_few  H x W, true where a vector has too few valid measurements (plot.temporal_stats)
%
%   C.uu, C.vv, C.uv    mean of u'u', v'v', u'v' in px^2 / frame^2, with u' = u - mean(u).
%   C.ww, C.uw, C.vw    the same with w (stereo-PIV only)
%
%   All results of plot.turbulence_map (standard deviation, TKE, Reynolds shear stresses, turbulence
%   intensity) follow from C, for any calibration. Normalised with N-1 like std and var. A frame
%   counts at a vector position only if all components are valid there, so that
%   abs(u'v') <= std(u) * std(v) always holds. NaN: less than two valid frames, or too_few.
%   Based on discussions with H.E. TOUHAMI (TKE), improved by Stefano M.
has_w = ~isempty(W);
grid_size = [size(U, 1) size(U, 2)];

% mean of the valid frames
n = zeros(grid_size);
mean_u = zeros(grid_size);
mean_v = zeros(grid_size);
mean_w = zeros(grid_size);
for k = 1:size(U, 3)
    valid = valid_vectors(U, V, W, k);
    u = double(U(:,:,k));
    v = double(V(:,:,k));
    n = n + valid;
    mean_u(valid) = mean_u(valid) + u(valid);
    mean_v(valid) = mean_v(valid) + v(valid);
    if has_w
        w = double(W(:,:,k));
        mean_w(valid) = mean_w(valid) + w(valid);
    end
end
mean_u = mean_u ./ n;
mean_v = mean_v ./ n;
mean_w = mean_w ./ n;

% products of the fluctuations, one frame after the other (no second copy of the series)
C.uu = zeros(grid_size);
C.vv = zeros(grid_size);
C.uv = zeros(grid_size);
if has_w
    C.ww = zeros(grid_size);
    C.uw = zeros(grid_size);
    C.vw = zeros(grid_size);
end
for k = 1:size(U, 3)
    missing = ~valid_vectors(U, V, W, k);
    u = double(U(:,:,k)) - mean_u;
    v = double(V(:,:,k)) - mean_v;
    u(missing) = 0;
    v(missing) = 0;
    C.uu = C.uu + u .* u;
    C.vv = C.vv + v .* v;
    C.uv = C.uv + u .* v;
    if has_w
        w = double(W(:,:,k)) - mean_w;
        w(missing) = 0;
        C.ww = C.ww + w .* w;
        C.uw = C.uw + u .* w;
        C.vw = C.vw + v .* w;
    end
end

names = fieldnames(C);
for i = 1:numel(names)
    map = C.(names{i}) ./ (n - 1);
    map(n < 2 | too_few) = NaN;
    C.(names{i}) = map;
end
end

function valid = valid_vectors(U, V, W, k)
valid = ~isnan(U(:,:,k)) & ~isnan(V(:,:,k));
if ~isempty(W)
    valid = valid & ~isnan(W(:,:,k));
end
end
