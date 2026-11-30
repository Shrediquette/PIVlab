function show_active_camera
%SHOW_ACTIVE_CAMERA Update the GUI for the active camera (image list, frame slider, controls, image).
%   stereo.show_active_camera
% Used after stereo.switch_camera and after a stereo import. The frame number stays the same (both
% cameras have the same number of image pairs).
handles = gui.gethand;
filename = gui.retr('filename');
if ~isempty(filename)
    set(handles.filenamebox, 'String', filename, 'Value', 1); % names of this camera (fast)
    gui.select_in_image_list % the image shown; slow for long lists: only while the list is shown
end
gui.sliderrange(0);
gui.update_dependent_controls(handles);
if ~isempty(gui.retr('filepath'))
    gui.sliderdisp(gui.retr('pivlab_axis'));
end
end
