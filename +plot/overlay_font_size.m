function font_size = overlay_font_size(ax, kind, area)
%OVERLAY_FONT_SIZE Font size in pixels of the overlay texts: a share of the size of the image on the screen.
%   font_size = plot.overlay_font_size(ax, kind, area)
%   kind    'small' (details, labels), 'normal' (status, hints), 'demo' (demonstration of the camera calibration),
%           'large' (displacement, wait messages) or 'sharpness' (read while standing at the camera)
%   area    [x y width height] of the camera image in the axes, [] = the whole axes
[~, width, height] = plot.overlay_area(ax, area);
image_size = min(height, 0.8 * width);
small = max(11, 0.016 * image_size);
normal = max(14, 0.02 * image_size);
switch kind
    case 'small'
        font_size = small;
    case 'normal'
        font_size = normal;
    case 'demo'
        font_size = 1.5 * normal;
    case 'large'
        font_size = max(1.5 * small, 0.045 * image_size);
    case 'sharpness'
        font_size = max(small, min(48, 0.06 * image_size));
end
end
