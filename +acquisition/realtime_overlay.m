function overlay = realtime_overlay(overlay, target_axis, r, texts)
%REALTIME_OVERLAY Arrows and text of the live displacement in the PIV preview.
%   overlay = acquisition.realtime_overlay(overlay, target_axis, r, texts)
%   overlay   [] at the start; the same graphics objects are updated with every call
%   r         result of acquisition.realtime_calculate, or [] for no arrows
%   texts     [] = no change, or a struct:
%     numbers   cell, one line each: large, at the top of the block; {} = none
%     status    cell, one line each: small, below the numbers
%     hint      below the status: result of acquisition.realtime_hint, or [] for no hint
%   acquisition.realtime_overlay(overlay) removes everything.
if nargin == 1
    if ~isempty(overlay)
        delete([overlay.arrows overlay.numbers overlay.status overlay.hint]);
        if isvalid(overlay.axis)
            plot.overlay_layout(overlay.axis)
        end
    end
    overlay = [];
    return
end
if isempty(overlay) || ~all(isvalid([overlay.arrows overlay.numbers overlay.status overlay.hint]))
    acquisition.realtime_overlay(overlay);
    overlay = new_overlay(target_axis);
end
if isempty(r)
    set(overlay.arrows, 'Visible', 'off');
else
    x = double(r.x);
    y = double(r.y);
    u = double(r.u);
    v = double(r.v);
    [skip, scale] = arrow_length(overlay.handles, x, y, u, v);
    set(overlay.arrows, 'XData', x(1:skip:end, 1:skip:end), 'YData', y(1:skip:end, 1:skip:end), ...
        'UData', u(1:skip:end, 1:skip:end) * scale, 'VData', v(1:skip:end, 1:skip:end) * scale, 'Visible', 'on');
end
if ~isempty(texts)
    show_texts(overlay, target_axis, texts);
end
end

function show_texts(overlay, target_axis, texts)
% one block below the status text of the camera image: numbers, status, hint
set(overlay.numbers, 'String', texts.numbers);
set(overlay.status, 'String', texts.status);
set(overlay.hint, 'String', '');
if ~isempty(texts.hint)
    switch texts.hint.state
        case 'reduce'
            meaning = 'warning';
        case 'ok'
            meaning = 'ok';
        case 'increase'
            meaning = 'note';
        otherwise
            meaning = 'unknown';
    end
    set(overlay.hint, 'String', texts.hint.text);
    plot.overlay_style(overlay.hint, meaning)
end
plot.overlay_layout(target_axis)
end

function [skip, scale] = arrow_length(handles, x, y, u, v)
% Every skip-th vector is drawn, with the length displacement * scale: the settings of "Modify plot appearance",
% as in the normal vector display, but at most 2500 arrows.
[skip, scale] = plot.scale_vector_display(handles, x, y, u, v);
if ~isfinite(skip) || skip < 1 % no valid entry
    skip = 1;
end
skip = max(round(skip), ceil(sqrt(numel(u) / 2500)));
if get(handles.autoscale_vec, 'Value') == 1
    scale = plot.vector_scale_core(x, y, u, v, 1, skip, []); % for the vectors that are drawn
elseif ~isnumeric(scale) || ~isscalar(scale) || ~isfinite(scale) % no valid entry
    scale = 5; % default
end
end

function overlay = new_overlay(target_axis)
overlay.handles = gui.gethand;
overlay.axis = target_axis;
next_plot = target_axis.NextPlot;
target_axis.NextPlot = 'add'; % keep the camera image
set(target_axis, 'XLim', target_axis.XLim, 'YLim', target_axis.YLim); % fixed limits: arrows are cut at the image border
overlay.arrows = quiver(target_axis, 1, 1, 0, 0, 'off', 'Color', [0 1 0], 'LineWidth', 1, 'HitTest', 'off', 'PickableParts', 'none', ...
    'Clipping', 'on', 'Visible', 'off', 'Tag', 'realtime_piv_arrows');
overlay.numbers = plot.overlay_text(target_axis, 'realtime_piv_numbers', '', 'top left', 'large');
overlay.status = plot.overlay_text(target_axis, 'realtime_piv_status', '', 'top left', 'small');
overlay.hint = plot.overlay_text(target_axis, 'realtime_piv_hint', '', 'top left', 'small');
target_axis.NextPlot = next_plot;
end
