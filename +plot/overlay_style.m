function overlay_style(t, meaning)
%OVERLAY_STYLE Colours of an overlay text (plot.overlay_text) by its meaning.
%   plot.overlay_style(t, meaning)
%   meaning  ''                      white on the semi-transparent black box
%            'ok'                    green
%            'note'                  yellow
%            'warning'               light red
%            'unknown'               grey
%            'error'                 white on a red box
%            'camera 1', 'camera 2'  coloured box (stereo.camera_colors)
%   The caller calls plot.overlay_layout afterwards.
color = [1 1 1];
box = []; % own colour of the box, [] = standard box
switch meaning
    case 'ok'
        color = [0.3 1 0.3];
    case 'note'
        color = [1 1 0];
    case 'warning'
        color = [1 0.35 0.35];
    case 'unknown'
        color = [0.8 0.8 0.8];
    case 'error'
        box = [0.7 0 0];
    case 'camera 1'
        [box, color] = stereo.camera_colors(1);
    case 'camera 2'
        [box, color] = stereo.camera_colors(2);
end
overlay = getappdata(t, 'overlay');
overlay.box = box;
setappdata(t, 'overlay', overlay);
if isempty(box)
    box = [0 0 0 0.6];
end
set(t, 'Color', color, 'BackgroundColor', box);
end
