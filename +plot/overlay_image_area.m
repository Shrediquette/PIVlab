function area = overlay_image_area(x_offset, image_size)
%OVERLAY_IMAGE_AREA Area of a camera image in the axes, for plot.overlay_text.
%   area = plot.overlay_image_area(x_offset, image_size)
%   x_offset     the image starts at x = x_offset + 1 (two cameras side by side)
%   image_size   [height width]
%   area         [x y width height]
area = [x_offset + 0.5, 0.5, image_size(2), image_size(1)];
end
