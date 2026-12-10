function result = calib_edge_width(img, imagePoints, patternDims, markerRatio)
%CALIB_EDGE_WIDTH Blur of a ChArUco board image: width of the checker edges.
%   result = acquisition.calib_edge_width(img, imagePoints, patternDims, markerRatio)
%   img          camera image (any class; first channel used)
%   imagePoints  N x 2 corners in img (order of preproc.cam_board_corners, NaN = not found). Their exact
%                position does not matter (the profile is fitted with its own position), only the direction of
%                the edges and the checker spacing: corners from a reduced image are good enough.
%   patternDims  [rows columns] of checkers
%   markerRatio  marker size / checker size
%   result       .p80     80th percentile of the edge widths of the board [px]
%                .median  median [px]
%                .u, .v   median of the edges along the board's x (u) and along its y (v): different widths of
%                         the two directions = motion blur, equal widths = defocus
%                .n       number of edges measured
%   Width = sigma of a Gaussian blur [px]. A perfectly sharp edge gives about 0.4 px (pixel size).
%   Method: across each checker edge (middle 40 % of the edge, between two neighbouring corners) the pixels are
%   sorted by their distance to the line through the corners and averaged in 0.25 px bins (oversampled profile,
%   no interpolation of the image, as the slanted-edge method of ISO 12233). Next to a black checker lies the white
%   margin of the marker square and then the black border of the marker: the profile is a white bar between two
%   black areas. It is fitted with a Gaussian-blurred bar (blur sigma and bar width on a grid, black level and
%   contrast by least squares), so the marker border close to the edge does not shorten the width as a 25-75 %
%   rise distance would (for 39 px checkers 1.5 px blur read 1.2 px that way).
%   At most 150 edges, spread over the board, are measured.
%   Used by the automatic capture of calibration images (PIVlab_capture_charuco_detector).
result.p80 = NaN;
result.median = NaN;
result.u = NaN;
result.v = NaN;
result.n = 0;
if size(img, 3) > 1
	img = img(:, :, 1);
end
[X, Y] = preproc.cam_corner_grid(imagePoints, patternDims);
[rows, cols] = size(X);
% edges between two found corners: [i j i2 j2 direction]
list = zeros(2 * rows * cols, 5);
n = 0;
for i = 1:rows
	for j = 1:cols
		for d = 1:2
			if d == 1
				i2 = i;
				j2 = j + 1;
			else
				i2 = i + 1;
				j2 = j;
			end
			if i2 <= rows && j2 <= cols && ~isnan(X(i, j)) && ~isnan(X(i2, j2))
				n = n + 1;
				list(n, :) = [i j i2 j2 d];
			end
		end
	end
end
if n == 0
	return
end
list = list(1:n, :);
if n > 150
	list = list(round(linspace(1, n, 150)), :);
end
widths = NaN(size(list, 1), 1);
contrast = NaN(size(list, 1), 1);
for k = 1:size(list, 1)
	i = list(k, 1);
	j = list(k, 2);
	p1 = [X(i, j) Y(i, j)];
	p2 = [X(list(k, 3), list(k, 4)) Y(list(k, 3), list(k, 4))];
	spacing = checker_spacing(X, Y, list(k, :), p1, p2);
	[widths(k), contrast(k)] = one_edge(img, p1, p2, spacing, markerRatio);
end
direction = list(:, 5);
% edges with little contrast (glare, shadow) are not used
good = ~isnan(widths) & contrast >= 0.3 * median(contrast, 'omitnan');
if ~any(good)
	return
end
result.p80 = prctile(widths(good), 80);
result.median = median(widths(good));
result.u = median(widths(good & direction == 1));
result.v = median(widths(good & direction == 2));
result.n = nnz(good);
end

function spacing = checker_spacing(X, Y, edge, p1, p2)
%size of a checker across the edge [px]: distance of the neighbouring parallel corner rows (on a tilted board
%it differs from the length of the edge)
t = (p2 - p1) / norm(p2 - p1);
nrm = [-t(2) t(1)];
[rows, cols] = size(X);
d = zeros(0, 1);
for side = [-1 1]
	for m = 1:2
		if m == 1
			i = edge(1);
			j = edge(2);
		else
			i = edge(3);
			j = edge(4);
		end
		if edge(5) == 1
			i = i + side; % edge along the board's x: neighbours in the next rows
		else
			j = j + side;
		end
		if i >= 1 && i <= rows && j >= 1 && j <= cols && ~isnan(X(i, j))
			if m == 1
				q = p1;
			else
				q = p2;
			end
			d(end + 1, 1) = abs(([X(i, j) Y(i, j)] - q) * nrm'); %#ok<AGROW>
		end
	end
end
if isempty(d)
	spacing = norm(p2 - p1);
else
	spacing = mean(d);
end
end

function [sigma, contrast] = one_edge(img, p1, p2, spacing, markerRatio)
sigma = NaN;
contrast = NaN;
len = norm(p2 - p1);
gap = spacing * (1 - markerRatio) / 2; % white margin between the checker edge and the black border of the marker
bit = spacing * markerRatio / 6; % one bit of a 4x4 marker (with its border: 6 bits); the border bit is black
if len < 8 || gap < 1.5
	return
end
t = (p2 - p1) / len;
nrm = [-t(2) t(1)];
half = gap + 0.5 * bit; % profile: black checker, white margin, half the marker border; same on the other side
c = (p1 + p2) / 2;
r = ceil(0.2 * len + half) + 1;
xr = max(1, floor(c(1) - r)):min(size(img, 2), ceil(c(1) + r));
yr = max(1, floor(c(2) - r)):min(size(img, 1), ceil(c(2) + r));
if numel(xr) < 2 * r || numel(yr) < 2 * r % edge (partly) outside the image
	return
end
[xx, yy] = meshgrid(xr, yr);
along = (xx - c(1)) * t(1) + (yy - c(2)) * t(2);
across = (xx - c(1)) * nrm(1) + (yy - c(2)) * nrm(2);
in = abs(along) <= 0.2 * len & abs(across) <= half; % middle 40 % of the edge
dist = across(in);
val = double(img(sub2ind(size(img), yy(in), xx(in))));
bin = 0.25;
edges = -half:bin:half;
k = discretize(dist, edges);
inside = ~isnan(k);
nb = numel(edges) - 1;
prof = accumarray(k(inside), val(inside), [nb 1]) ./ accumarray(k(inside), 1, [nb 1]); % mean per bin, empty: NaN
x = edges(1:end - 1)' + bin / 2;
ok = ~isnan(prof);
x = x(ok);
prof = prof(ok);
if numel(prof) < 12
	return
end
% white bar on the positive side
if mean(prof(x > 0 & x < gap)) < mean(prof(x < 0 & x > -gap))
	x = -flipud(x);
	prof = flipud(prof);
end
% centre of the bar: middle of the two half-height crossings (exact for a symmetric blurred bar)
low = min(prof);
level = (low + max(prof)) / 2;
above = prof >= level;
first = find(above, 1, 'first');
last = find(above, 1, 'last');
if isempty(first) || first == 1 || last == numel(prof)
	return
end
x1 = x(first - 1) + (level - prof(first - 1)) / (prof(first) - prof(first - 1)) * (x(first) - x(first - 1));
x2 = x(last) + (level - prof(last)) / (prof(last + 1) - prof(last)) * (x(last + 1) - x(last));
centre = (x1 + x2) / 2;
% grid of blur and bar width (blur first in 0.2 px steps, then 0.05 px around the best); black level and contrast
% by least squares for each
u = x - centre;
widths = gap * (0.7:0.05:1.3);
fit = fit_bar(u, prof, 0.2:0.2:5, widths);
[~, best] = min(fit.sse);
fit = fit_bar(u, prof, max(0.2, fit.sigma(best) - 0.2):0.05:(fit.sigma(best) + 0.2), widths);
[~, best] = min(fit.sse);
contrast = fit.contrast(best);
if contrast <= 0
	return
end
sigma = fit.sigma(best);
% the grid is 0.05 px: parabola through the neighbours in sigma refines it
same = find(fit.width == fit.width(best));
pos = find(same == best);
if pos > 1 && pos < numel(same)
	e = fit.sse(same(pos - 1:pos + 1));
	denom = e(1) - 2 * e(2) + e(3);
	if denom > 0
		sigma = sigma + 0.05 * 0.5 * (e(1) - e(3)) / denom;
	end
end
end

function fit = fit_bar(u, prof, sigmas, widths)
%Gaussian-blurred white bar of width w centred at u = 0, fitted to the profile for each blur sigma and width:
%black level and contrast by least squares. Row vectors over the grid: .sigma .width .sse .contrast
[S, G] = meshgrid(sigmas, widths);
fit.sigma = S(:)';
fit.width = G(:)';
B = 0.5 * (erf((u + fit.width / 2) ./ (sqrt(2) * fit.sigma)) - erf((u - fit.width / 2) ./ (sqrt(2) * fit.sigma)));
Bc = B - mean(B, 1);
yc = prof - mean(prof);
Sby = yc' * Bc;
Sbb = sum(Bc.^2, 1);
fit.sse = sum(yc.^2) - Sby.^2 ./ Sbb;
fit.contrast = Sby ./ Sbb;
end
