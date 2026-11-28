function set_image_area(kind)
%SET_IMAGE_AREA What the image area of PIVlab shows: 'camera' (camera images of acquisition.live_images: live
%image, PIV capture, also after Stop), 'loaded' (loaded images, gui.sliderdisp) or '' (logo, gui.displogo).
%Read by acquisition.camera_view_active: with loaded images, the CAM button is the camera switch of stereo-PIV,
%otherwise it chooses the cameras shown. The CAM button is updated when this changes.
if strcmp(gui.retr('image_area'), kind)
    return
end
gui.put('image_area', kind);
if isfield(gui.gethand, 'stereo_camera_toggle') % not while PIVlab starts (logo before the Tools panel exists)
    acquisition.camera_view_button
end
end
