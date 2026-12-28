function camera_info_box(lines)
%CAMERA_INFO_BOX "Connected to: ..." (detected camera) in the bottom right corner of the image area.
%   acquisition.camera_info_box(lines)
old = findobj('tag', 'cam_info_box');
plot.overlay_text(gui.retr('pivlab_axis'), 'cam_info_box', lines, 'bottom right', 'normal', [], 'ok');
delete(old)
end
