function [x, width, height, zoom] = overlay_area(ax, area)
%OVERLAY_AREA Where a camera image is shown in the axes, for the overlay texts.
%   [x, width, height, zoom] = plot.overlay_area(ax, area)
%   area            [x y width height] of the camera image in the axes, [] = the whole axes
%   x               [left right] border, 0 = left and 1 = right border of the shown image
%   width, height   size on the screen in pixels
%   zoom            screen pixels per image pixel
position = getpixelposition(ax);
x_range = diff(ax.XLim);
y_range = diff(ax.YLim);
zoom = min(position(3) / x_range, position(4) / y_range); % the image fills the axes in one direction only
width = zoom * x_range;
height = zoom * y_range;
x = [0 1];
if ~isempty(area)
    x = ([area(1), area(1) + area(3)] - ax.XLim(1)) / x_range;
    x = min(max(x, 0), 1);
end
width = width * diff(x);
end
