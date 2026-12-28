function overlay_layout(ax)
%OVERLAY_LAYOUT Font size and position of all overlay texts (plot.overlay_text) for the size of the image on the
%screen. The texts of one place (e.g. 'top left') are stacked without overlap, in one common box; texts with a
%coloured box (camera label, error) keep it. If they do not fit, they get smaller, and those that would not be
%readable are hidden. Texts of a camera that is not in the view are hidden too.
%   plot.overlay_layout(ax)
%   Called for every new text, when the texts of the live image change and when the window is resized.
texts = flip(findobj(ax, 'Type', 'text')); % in the order in which they were created
screen = struct(); % size of the image on the screen
[~, screen.width, screen.height] = plot.overlay_area(ax, []);
screen.pixels_per_point = get(groot, 'ScreenPixelsPerInch') / 72;
names = {}; % stacks: one per place and camera
stacks = {};
for k = 1:numel(texts)
    overlay = getappdata(texts(k), 'overlay');
    if isempty(overlay) || isempty(char(texts(k).String))
        continue
    end
    if isnumeric(overlay.place) % label at a position of the axes
        texts(k).FontSize = plot.overlay_font_size(ax, overlay.kind, overlay.area);
        continue
    end
    x = plot.overlay_area(ax, overlay.area);
    if x(1) >= x(2)
        texts(k).Visible = 'off';
        continue
    end
    if strcmp(overlay.place, 'bottom left') && reference_vector_there(ax)
        overlay.place = 'bottom right';
    end
    name = sprintf('%s %.2f', overlay.place, x(1));
    s = find(strcmp(names, name));
    if isempty(s)
        s = numel(names) + 1;
        names{s} = name; %#ok<AGROW>
        stacks{s} = struct('place', overlay.place, 'x', x, 'texts', texts(k)); %#ok<AGROW>
    else
        stacks{s}.texts(end + 1) = texts(k);
        stacks{s}.x(2) = max(stacks{s}.x(2), x(2));
    end
end
boxes = zeros(0, 4);
used = zeros(1, numel(names)); % width of each stack
for right = [false true] % the texts on the right get the width that is left
    for s = 1:numel(names)
        if endsWith(stacks{s}.place, 'right') ~= right
            continue
        end
        occupied = 0;
        if right
            occupied = sum(used(strcmp(names, strrep(names{s}, 'right', 'left'))));
        end
        [used(s), box] = arrange(ax, screen, stacks{s}, occupied);
        boxes = [boxes; box]; %#ok<AGROW>
    end
end
draw_boxes(ax, boxes)
end

function [used, box] = arrange(ax, screen, stack, occupied)
% occupied: width of the texts in the opposite corner, used: width of this stack (share of the axes)
% box: [left bottom width height] of the common box, [] = none
gap = 0.01; % distance to the image border
used = 0;
box = [];
texts = stack.texts;
n = numel(texts);
sizes = zeros(1, n);
widths = zeros(1, n);
heights = zeros(1, n);
own_box = false(1, n);
available = diff(stack.x) - 2 * gap;
if occupied > 0
    available = max(available - occupied - gap, available / 4);
end
for k = 1:n
    overlay = getappdata(texts(k), 'overlay');
    own_box(k) = ~isempty(overlay.box);
    sizes(k) = plot.overlay_font_size(ax, overlay.kind, overlay.area);
    [widths(k), heights(k)] = text_size(screen, texts(k), sizes(k));
    if widths(k) > available
        sizes(k) = sizes(k) * available / widths(k);
        [widths(k), heights(k)] = text_size(screen, texts(k), sizes(k));
    end
end
shown = true(1, n);
room = 1 - 2 * gap;
if sum(heights) > room % too high for a low image
    [~, margin_y] = text_margin(screen, texts(1)); % the margins of the boxes do not shrink with the font
    shown = sizes * (room - 2 * n * margin_y) / (sum(heights) - 2 * n * margin_y) >= 7;
    shown(1) = true;
    margins = 2 * sum(shown) * margin_y;
    shrink = min(1, 0.97 * (room - margins) / (sum(heights(shown)) - margins));
    for k = find(shown)
        [widths(k), heights(k)] = text_size(screen, texts(k), sizes(k) * shrink);
    end
end
if ~all(isvalid(texts)) % reading the text size lets callbacks run (e.g. the CAM button, which deletes overlays)
    return
end
if startsWith(stack.place, 'top')
    top = 1 - gap;
elseif startsWith(stack.place, 'bottom')
    top = gap + sum(heights(shown));
else
    top = 0.5 + sum(heights(shown)) / 2;
end
used = max(widths(shown));
common_box = sum(shown & ~own_box) > 1;
for k = 1:n
    texts(k).Visible = matlab.lang.OnOffSwitchState(shown(k));
    if ~shown(k)
        continue
    end
    [margin_x, margin_y] = text_margin(screen, texts(k));
    if endsWith(stack.place, 'left')
        alignment = 'left';
        left = stack.x(1) + gap;
        x = left + margin_x;
    elseif endsWith(stack.place, 'right')
        alignment = 'right';
        left = stack.x(2) - gap - widths(k);
        x = stack.x(2) - gap - margin_x;
    else
        alignment = 'center';
        x = mean(stack.x);
        left = x - widths(k) / 2;
    end
    set(texts(k), 'HorizontalAlignment', alignment, 'VerticalAlignment', 'top', 'Position', [x, top - margin_y, 0]);
    top = top - heights(k);
    if own_box(k)
        continue
    end
    if common_box
        texts(k).BackgroundColor = 'none';
        if isempty(box)
            box = [left, top, 0, heights(k)];
        end
        box = [min(box(1), left), top, max(box(3), widths(k)), box(2) + box(4) - top];
    else
        texts(k).BackgroundColor = [0 0 0 0.6];
    end
end
end

function [width, height] = text_size(screen, t, font_size)
% size of the box, as a share of the axes
width = 0;
height = 0;
if isvalid(t)
    t.FontSize = font_size;
    extent = t.Extent;
    if isvalid(t)
        [margin_x, margin_y] = text_margin(screen, t);
        width = extent(3) + 2 * margin_x;
        height = extent(4) + 2 * margin_y;
    end
end
end

function [margin_x, margin_y] = text_margin(screen, t)
margin = t.Margin * screen.pixels_per_point;
margin_x = margin / screen.width;
margin_y = margin / screen.height;
end

function draw_boxes(ax, boxes)
% common boxes, below all texts
old = findobj(ax, 'Type', 'patch', 'Tag', 'overlay_box');
delete(old(size(boxes, 1) + 1:end))
for k = 1:size(boxes, 1)
    x = ax.XLim(1) + diff(ax.XLim) * [boxes(k, 1), boxes(k, 1) + boxes(k, 3)];
    y = ax.YLim(2) - diff(ax.YLim) * [boxes(k, 2), boxes(k, 2) + boxes(k, 4)]; % the image y axis points down
    if k <= numel(old)
        set(old(k), 'XData', x([1 2 2 1]), 'YData', y([1 1 2 2]));
    else
        patch(ax, x([1 2 2 1]), y([1 1 2 2]), [0 0 0], 'FaceAlpha', 0.6, 'EdgeColor', 'none', 'Tag', 'overlay_box', ...
            'HitTest', 'off', 'PickableParts', 'none');
        is_text = strcmp(get(ax.Children, 'Type'), 'text');
        ax.Children = [ax.Children(is_text); ax.Children(~is_text)];
    end
end
end

function there = reference_vector_there(ax)
% reference vector in the bottom left corner
label = findobj(ax, 'Type', 'text', 'Tag', 'ref_vector');
there = ~isempty(label) && strcmp(label(1).HorizontalAlignment, 'left') && strcmp(label(1).VerticalAlignment, 'bottom');
end
