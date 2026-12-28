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
% one block below the yellow status text of the camera image: numbers, status, hint
set([overlay.numbers overlay.status overlay.hint], 'Visible', 'off');
[w, h, top, bottom] = free_area(target_axis);
small = max(11, 0.016 * h); % font sizes in pixels: share of the image on the screen (the window can be resized)
block = overlay.status;
sizes = small;
set(overlay.status, 'String', texts.status);
if ~isempty(texts.numbers)
    set(overlay.numbers, 'String', texts.numbers);
    block = [overlay.numbers block];
    sizes = [max(0.05 * h, 1.5 * small) sizes];
end
if ~isempty(texts.hint)
    switch texts.hint.state
        case 'reduce'
            colour = [1 0.35 0.35];
        case 'ok'
            colour = [0.3 1 0.3];
        case 'increase'
            colour = [1 1 0];
        otherwise
            colour = [0.8 0.8 0.8];
    end
    set(overlay.hint, 'String', texts.hint.text, 'Color', colour);
    block = [block overlay.hint];
    sizes = [sizes small];
end
heights = zeros(size(block)); % share of the image
for k = 1:numel(block)
    [width, heights(k)] = text_size(block(k), sizes(k), w, h);
    if width > 0.98 % too wide for a narrow image
        sizes(k) = sizes(k) * 0.98 / width;
        [~, heights(k)] = text_size(block(k), sizes(k), w, h);
    end
end
shrink = min(1, 0.97 * (top - bottom) / sum(heights)); % too high for a low image
readable = sizes * shrink >= 7;
readable(1) = true; % in a very small image only the numbers (or the message)
block = block(readable);
sizes = sizes(readable);
heights = heights(readable);
shrink = min(1, 0.97 * (top - bottom) / sum(heights));
if shrink < 1
    for k = 1:numel(block)
        [~, heights(k)] = text_size(block(k), sizes(k) * shrink, w, h);
    end
end
for k = 1:numel(block)
    set(block(k), 'Position', [0.01 top 0], 'Visible', 'on');
    top = top - heights(k);
end
end

function [width, height] = text_size(t, font_size, w, h)
% as a share of the image, with the margin of the background
set(t, 'FontSize', font_size);
margin = 2 * t.Margin * get(groot, 'ScreenPixelsPerInch') / 72;
width = t.Extent(3) + margin / w;
height = t.Extent(4) + margin / h;
end

function [w, h, top, bottom] = free_area(target_axis)
% w, h: size of the image on the screen in pixels (it fills the axes in one direction only)
% top, bottom: free height for the text (0 = lower, 1 = upper image border), below the yellow status text of the capture
% loops (at pixel 100, 100), or above it in a very low image
position = getpixelposition(target_axis);
image_h = diff(target_axis.YLim);
zoom = min(position(3) / diff(target_axis.XLim), position(4) / image_h);
w = zoom * diff(target_axis.XLim);
h = zoom * image_h;
status_text = 1 - 100 / image_h;
half_line = 14 / h;
top = status_text - half_line;
bottom = 0.01;
if 1 - status_text > status_text
    top = 0.99;
    bottom = status_text + half_line;
end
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
next_plot = target_axis.NextPlot;
target_axis.NextPlot = 'add'; % keep the camera image
set(target_axis, 'XLim', target_axis.XLim, 'YLim', target_axis.YLim); % fixed limits: arrows are cut at the image border
overlay.arrows = quiver(target_axis, 1, 1, 0, 0, 'off', 'Color', [0 1 0], 'LineWidth', 1, 'HitTest', 'off', 'PickableParts', 'none', ...
    'Clipping', 'on', 'Visible', 'off', 'Tag', 'realtime_piv_arrows');
overlay.numbers = acquisition.calib_overlay('text', target_axis, 'realtime_piv_numbers');
overlay.status = acquisition.calib_overlay('text', target_axis, 'realtime_piv_status');
overlay.hint = acquisition.calib_overlay('text', target_axis, 'realtime_piv_hint');
set([overlay.numbers overlay.status overlay.hint], 'Units', 'normalized', 'FontUnits', 'pixels', 'Visible', 'off');
target_axis.NextPlot = next_plot;
end
