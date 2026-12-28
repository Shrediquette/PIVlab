function autofocus_notification(running)
%AUTOFOCUS_NOTIFICATION "Autofocus running" on the live image (called by the camera drivers with every image).
%   acquisition.autofocus_notification(running)   1: show it (the box blinks with every call), 0: remove it
hint = findobj('tag', 'auto_focus_active');
if running ~= 1
    delete(hint);
    return
end
if isempty(hint)
    plot.overlay_text(gui.retr('pivlab_axis'), 'auto_focus_active', 'Autofocus running, please wait...', 'centre', 'large');
elseif hint(1).BackgroundColor(1) == 0
    hint(1).BackgroundColor = [0.25 0.25 0.25 0.6];
else
    plot.overlay_style(hint(1), '')
end
end
