function draw_circle_series(ax, x, center, radius, tag)
%DRAW_CIRCLE_SERIES The smaller circles of a circle series, with the start point and direction of the extraction.
%   extract.draw_circle_series(ax, x, center, radius, tag)
%   x        x coordinates of the vectors (the circles have the distance of the vectors)
%   radius   of the outer circle
stepsize = ceil(x(1,2) - x(1,1));
radii = linspace(stepsize, radius - stepsize, round((radius - stepsize) / stepsize));
for r = radii
    drawcircle(ax, 'Center', center, 'Radius', r, 'Tag', tag, 'Deletable', 0, 'FaceAlpha', 0, 'FaceSelectable', 0, 'InteractionsAllowed', 'none');
end
arrow_left = char(8592);
arrow_right = char(8594);
label(ax, center(1), center(2) + radius, ' start/end', 90, tag)
label(ax, center(1), center(2) + radius + 8, arrow_right, 0, tag)
label(ax, center(1), center(2) - radius - 8, arrow_left, 0, tag)
label(ax, center(1) - radius - 8, center(2), arrow_left, 90, tag)
label(ax, center(1) + radius + 8, center(2), arrow_right, 90, tag)
end

function label(ax, x, y, string, rotation, tag)
t = plot.overlay_text(ax, tag, string, [x y], 'small');
t.Rotation = rotation;
end
