function overlay = realtime_overlay(overlay, target_axis, r, status, hint)
%REALTIME_OVERLAY Arrows and text of the live displacement in the PIV preview.
%   overlay = acquisition.realtime_overlay(overlay, target_axis, r, status, hint)
%   overlay   [] at the start; the same graphics objects are updated with every call
%   r         result of acquisition.realtime_calculate, or [] for no arrows
%   status    text for the lower left corner (cell, one line each)
%   hint      result of acquisition.realtime_hint, or [] for no hint
%   acquisition.realtime_overlay(overlay) removes everything.
if nargin == 1
    if ~isempty(overlay)
        delete([overlay.arrows overlay.status overlay.hint]);
    end
    overlay = [];
    return
end
if isempty(overlay) || ~all(isvalid([overlay.arrows overlay.status overlay.hint]))
    acquisition.realtime_overlay(overlay);
    overlay = new_overlay(target_axis);
end
set([overlay.arrows overlay.hint], 'Visible', 'off');
if ~isempty(r)
    skip = max(1, ceil(sqrt(numel(r.u) / 2500))); % at most 2500 arrows
    x = double(r.x(1:skip:end, 1:skip:end));
    y = double(r.y(1:skip:end, 1:skip:end));
    u = double(r.u(1:skip:end, 1:skip:end));
    v = double(r.v(1:skip:end, 1:skip:end));
    length_px = sort(hypot(u(~isnan(u)), v(~isnan(u))));
    if ~isempty(length_px) && size(x, 2) > 1
        % long arrows (95 % of them are shorter) = 1.5 grid distances; the scale follows slowly, without jumps
        scale = 1.5 * (x(1, 2) - x(1, 1)) / max(length_px(ceil(0.95 * numel(length_px))), 0.5);
        if isempty(overlay.scale) || scale > 3 * overlay.scale || scale < overlay.scale / 3
            overlay.scale = scale;
        else
            overlay.scale = 0.8 * overlay.scale + 0.2 * scale;
        end
        set(overlay.arrows, 'XData', x, 'YData', y, 'UData', u * overlay.scale, 'VData', v * overlay.scale, 'Visible', 'on');
    end
end
set(overlay.status, 'String', status);
if ~isempty(hint)
    switch hint.state
        case 'reduce'
            colour = [1 0.35 0.35];
        case 'ok'
            colour = [0.3 1 0.3];
        case 'increase'
            colour = [1 1 0];
        otherwise
            colour = [0.8 0.8 0.8];
    end
    set(overlay.hint, 'String', hint.text, 'Color', colour, 'Visible', 'on');
end
end

function overlay = new_overlay(target_axis)
next_plot = target_axis.NextPlot;
target_axis.NextPlot = 'add'; % keep the camera image
set(target_axis, 'XLim', target_axis.XLim, 'YLim', target_axis.YLim); % fixed limits: arrows are cut at the image border
overlay.arrows = quiver(target_axis, 1, 1, 0, 0, 'off', 'Color', [0 1 0], 'LineWidth', 1, 'HitTest', 'off', 'PickableParts', 'none', ...
    'Clipping', 'on', 'Visible', 'off', 'Tag', 'realtime_piv');
overlay.status = text(target_axis, 0.01, 0.02, '', 'Units', 'normalized', 'VerticalAlignment', 'bottom', 'Color', [1 1 1], ...
    'BackgroundColor', [0 0 0], 'HitTest', 'off', 'Tag', 'realtime_piv');
overlay.hint = text(target_axis, 0.99, 0.98, '', 'Units', 'normalized', 'VerticalAlignment', 'top', 'HorizontalAlignment', 'right', ...
    'FontWeight', 'bold', 'BackgroundColor', [0 0 0], 'Visible', 'off', 'HitTest', 'off', 'Tag', 'realtime_piv');
overlay.scale = [];
target_axis.NextPlot = next_plot;
end
