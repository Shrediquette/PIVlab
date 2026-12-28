function draw_camera_label(target_axis)
%DRAW_CAMERA_LABEL Coloured "CAMERA 1" / "CAMERA 2" label in the top left corner of the image (stereo-PIV).
%   stereo.draw_camera_label(target_axis): only in stereo mode; the old label is removed first.
delete(findobj(target_axis, 'Tag', 'stereo_camera_label'));
if ~isequal(gui.retr('stereomode'), 1)
    return
end
active = gui.retr('stereo_active_camera');
if isempty(active)
    active = 1;
end
name = ['camera ' int2str(active)];
plot.overlay_text(target_axis, 'stereo_camera_label', [' ' upper(name) ' '], 'top left', 'normal', [], name);
end
