function active = camera_view_active()
%CAMERA_VIEW_ACTIVE True when the CAM button of the Tools panel chooses the cameras shown in the image
%acquisition (acquisition.camera_view): Image Acquisition panel open and stereo acquisition (two cameras).
%Not when loaded images are shown (acquisition.set_image_area, e.g. after a stereo recording, which is loaded
%in stereo mode): then the CAM button is the camera switch of stereo-PIV.
handles = gui.gethand;
active = isfield(handles, 'multip24') && strcmp(get(handles.multip24, 'Visible'), 'on') && acquisition.capture_cameras == 2 ...
    && ~strcmp(gui.retr('image_area'), 'loaded');
end
