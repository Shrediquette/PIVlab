function t = overlay_text(ax, tag, lines, place, kind, area, meaning)
%OVERLAY_TEXT New text on top of an image, in the common style of all PIVlab overlays: white, bold, on a
%semi-transparent black box.
%   t = plot.overlay_text(ax, tag, lines, place, kind)
%   t = plot.overlay_text(ax, tag, lines, place, kind, area, meaning)
%   lines   char, or cell with one line each
%   place   'top left', 'top right', 'bottom left', 'bottom right' or 'centre': the texts of one place are stacked
%           in the order in which they were created (plot.overlay_layout)
%           [x y]: label at this position of the axes
%   kind    font size, see plot.overlay_font_size
%   area    camera image in the axes (plot.overlay_image_area), default []: the whole axes
%   meaning colours, see plot.overlay_style, default '': white
%   After a change of the text or of its style: plot.overlay_layout(ax).
if nargin < 6
    area = [];
end
if nargin < 7
    meaning = '';
end
t = text(ax, 0, 0, lines, 'Tag', tag, 'FontWeight', 'bold', 'FontUnits', 'pixels', 'Interpreter', 'none', ...
    'HitTest', 'off', 'PickableParts', 'none');
if isnumeric(place)
    set(t, 'Position', [place 0], 'Margin', 1, 'FontSize', plot.overlay_font_size(ax, kind, area));
else
    t.Units = 'normalized';
end
setappdata(t, 'overlay', struct('place', place, 'kind', kind, 'area', area));
plot.overlay_style(t, meaning)
if ~isnumeric(place)
    plot.overlay_layout(ax)
end
end
