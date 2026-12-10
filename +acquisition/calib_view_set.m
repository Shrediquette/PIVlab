function varargout = calib_view_set(what, varargin)
%CALIB_VIEW_SET The views of the ChArUco board taken so far by the automatic capture of calibration images, and
%the decision whether a new view adds information to the calibration.
%   state = acquisition.calib_view_set('init', imageSize)
%       empty set for a camera image of imageSize [height width]
%   K = acquisition.calib_view_set('camera_matrix', state)
%       camera matrix for acquisition.calib_view without a lens calibration: principal point at the image
%       centre, f = median of the f estimates of the views seen so far (1.2 x image width before the first
%       tilted view)
%   state = acquisition.calib_view_set('add_focal', state, view)
%       remembers the f estimate of a view (acquisition.calib_view; every view seen, also those not taken)
%   [is_new, reason] = acquisition.calib_view_set('is_new', state, view, last_only)
%       true when the view differs from all views taken (distance >= 1, see below) or fills an empty tilt
%       class. Not for filling empty cells of the image: small shifts of a large board across a cell border would
%       count. last_only (demo mode): compared with the last view only.
%       reason: text for the status block
%   state = acquisition.calib_view_set('add', state, view)
%       adds a view that was taken
%   lines = acquisition.calib_view_set('status', state)
%       status lines: number of views and image coverage, tilted views, what to do next
%   fraction = acquisition.calib_view_set('coverage', state)
%       part of the image cells that are covered
%   names = acquisition.calib_view_set('missing_tilts', state)
%       tilt classes without a view: 'left', 'right', 'top', 'bottom' (edge of the board to turn away)
%   names = acquisition.calib_view_set('empty_parts', state)
%       parts of the image ('top left corner', 'left part', 'centre', ...) with uncovered cells, farthest from the
%       centre first
%   Also used for the check of a calibration image set (preproc.cam_diagnose_calibration_geometry).
%
%   Distance of two views: sqrt of the sum of (difference / step)^2 over
%       tilt left/right and up/down   step 15 deg   (orientation of the board plane: determines f and the
%                                                    principal point)
%       position x and y              step 0.2      (fraction of the image width / height)
%       scale of the board (px/mm)    step 30 %     (distance of the board)
%   Rotation of the board in its own plane is not used: the plane stays the same, so the view adds no constraint
%   on the camera matrix (it only moves corners to other parts of the image, which the coverage counts).
%   Tilt classes: left, right, top, bottom edge of the board turned away from the camera by >= 20 deg.
%   Coverage: the image in cells (6 across); a cell is covered when the views taken have >= 3 corners in it.
%   Enough views for a calibration: all four tilt classes, >= 80 % of the cells covered and >= 10 views.
switch what
	case 'init'
		varargout{1} = init(varargin{1});
	case 'camera_matrix'
		varargout{1} = camera_matrix(varargin{1});
	case 'add_focal'
		varargout{1} = add_focal(varargin{:});
	case 'is_new'
		[varargout{1}, varargout{2}] = is_new(varargin{:});
	case 'add'
		varargout{1} = add_view(varargin{:});
	case 'status'
		varargout{1} = status_lines(varargin{1});
	case 'coverage'
		varargout{1} = coverage(varargin{1});
	case 'missing_tilts'
		varargout{1} = missing_tilts(varargin{1});
	case 'empty_parts'
		varargout{1} = empty_parts(varargin{1});
	otherwise
		error('acquisition:calib_view_set:what', 'Unknown action: %s', what);
end
end

function state = init(imageSize)
state.image_size = imageSize(1:2);
state.desc = zeros(0, 5); % [yaw pitch x y log(px_per_mm)], scaled by the steps, of the views taken (one row each)
state.tilts = zeros(1, 4); % views with the left, right, top, bottom edge turned away
cols = 6;
rows = max(2, round(cols * imageSize(1) / imageSize(2)));
state.coverage = zeros(rows, cols); % corners of the views taken per cell
state.f_estimates = zeros(0, 1);
end

function K = camera_matrix(state)
height = state.image_size(1);
width = state.image_size(2);
f = 1.2 * width;
if ~isempty(state.f_estimates)
	f = median(state.f_estimates);
end
K = [f 0 (width + 1) / 2; 0 f (height + 1) / 2; 0 0 1];
end

function state = add_focal(state, view)
if view.ok && ~isnan(view.f_estimate)
	state.f_estimates(end + 1, 1) = view.f_estimate;
	if numel(state.f_estimates) > 50
		state.f_estimates = state.f_estimates(end - 49:end);
	end
end
end

function d = descriptor(view)
d = [view.yaw / 15, view.pitch / 15, view.x / 0.2, view.y / 0.2, log(view.px_per_mm) / log(1.3)];
end

function [new, reason] = is_new(state, view, last_only)
if nargin < 3
	last_only = false;
end
new = false;
reason = 'No board pose';
if ~view.ok
	return
end
if isempty(state.desc)
	new = true;
	reason = 'New view';
	return
end
desc = state.desc;
if last_only
	desc = desc(end, :);
end
distance = min(sqrt(sum((desc - descriptor(view)).^2, 2)));
if distance >= 1
	new = true;
	reason = 'New view';
	return
end
if ~last_only
	classes = tilt_classes(view);
	if any(classes & state.tilts == 0)
		new = true;
		reason = 'New view (tilt)';
		return
	end
end
reason = 'Known view: move or tilt the board';
end

function state = add_view(state, view)
state.desc(end + 1, :) = descriptor(view);
state.tilts = state.tilts + tilt_classes(view);
state.coverage = state.coverage + corner_cells(state, view.corners);
end

function names = missing_tilts(state)
all_names = {'left', 'right', 'top', 'bottom'};
names = all_names(state.tilts == 0);
end

function classes = tilt_classes(view)
%left, right, top, bottom edge of the board turned away from the camera
classes = [view.yaw <= -20, view.yaw >= 20, view.pitch <= -20, view.pitch >= 20];
end

function counts = corner_cells(state, corners)
[rows, cols] = size(state.coverage);
counts = zeros(rows, cols);
if isempty(corners)
	return
end
c = min(cols, max(1, floor(corners(:, 1) / state.image_size(2) * cols) + 1));
r = min(rows, max(1, floor(corners(:, 2) / state.image_size(1) * rows) + 1));
for k = 1:numel(c)
	counts(r(k), c(k)) = counts(r(k), c(k)) + 1;
end
end

function fraction = coverage(state)
fraction = mean(state.coverage(:) >= 3);
end

function lines = status_lines(state)
covered = coverage(state);
n = size(state.desc, 1);
lines = {sprintf('Views: %d | Image covered: %d %%', n, round(100 * covered)), ...
	sprintf('Tilted views: left %d, right %d, top %d, bottom %d', state.tilts(1), state.tilts(2), state.tilts(3), state.tilts(4))};
missing = missing_tilts(state);
if ~isempty(missing)
	lines{end + 1} = ['Next: turn the ' missing{1} ' edge of the board away from the camera'];
elseif covered < 0.8
	names = empty_parts(state);
	lines{end + 1} = ['Next: hold the board in the ' names{1} ' of the image'];
elseif n < 10
	lines{end + 1} = 'Next: more views at other positions, distances and angles';
else
	lines{end + 1} = 'Enough views for a calibration';
end
end

function names = empty_parts(state)
%parts of the image (top left ... bottom right) with empty cells, the farthest from the centre first
[rows, cols] = size(state.coverage);
[cr, cc] = ndgrid(((1:rows) - 0.5) / rows, ((1:cols) - 0.5) / cols);
distance = (cr - 0.5).^2 + (cc - 0.5).^2;
empty = find(state.coverage < 3);
[~, order] = sort(distance(empty), 'descend');
vertical = {'top', 'middle', 'bottom'};
horizontal = {'left', 'centre', 'right'};
names = {};
for k = empty(order)'
	v = min(3, floor(cr(k) * 3) + 1);
	h = min(3, floor(cc(k) * 3) + 1);
	if v == 2 && h == 2
		name = 'centre';
	elseif v == 2
		name = [horizontal{h} ' part'];
	elseif h == 2
		name = [vertical{v} ' part'];
	else
		name = [vertical{v} ' ' horizontal{h} ' corner'];
	end
	if ~any(strcmp(names, name))
		names{end + 1} = name; %#ok<AGROW>
	end
end
end
