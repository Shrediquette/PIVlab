function t = status_text(ax, string)
%STATUS_TEXT Status of the camera in the top left corner of the camera image ("PIV preview", "Image nr.: 5").
%   t = acquisition.status_text(ax)           "Initializing..."
%   t = acquisition.status_text(ax, string)
%   The camera drivers change it with set(t, 'String', ...).
if nargin < 2
    string = 'Initializing...';
end
t = plot.overlay_text(ax, 'capture_status_text', string, 'top left', 'normal');
end
