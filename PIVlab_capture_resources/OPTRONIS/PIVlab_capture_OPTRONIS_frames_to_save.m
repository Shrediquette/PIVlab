function do_save_frames = PIVlab_capture_OPTRONIS_frames_to_save(OPTRONIS_vid, nr_of_images)
%PIVLAB_CAPTURE_OPTRONIS_FRAMES_TO_SAVE Number of frames to save after an OPTRONIS recording.
%   do_save_frames = PIVlab_capture_OPTRONIS_frames_to_save(OPTRONIS_vid, nr_of_images)
%   All frames of the recording, or after Abort the frames that all cameras recorded (only when the user wants
%   to save them; 0 otherwise). OPTRONIS_vid: videoinput, or cell array with one videoinput per camera.
if ~iscell(OPTRONIS_vid)
    OPTRONIS_vid = {OPTRONIS_vid};
end
hgui = getappdata(0, 'hgui');
do_save_frames = 0;
if getappdata(hgui, 'cancel_capture') ~= 1 %capture was not cancelled --> save all images from RAM to disk
    do_save_frames = nr_of_images*2;
    return
end
acquired = inf;
for k = 1:numel(OPTRONIS_vid)
    acquired = min(acquired, OPTRONIS_vid{k}.FramesAcquired);
end
if acquired > 4
    selec = gui.custom_msgbox('quest', hgui, 'Recording cancelled', 'Recording cancelled. Save acquired images?', 'modal', {'Yes','No'}, 'No');
    if strcmpi(selec, 'Yes')
        do_save_frames = floor(acquired/2)*2 - 2;
        gui.put('cancel_capture', 0); %set cancel to zero to enable getting captured frames to gui.
    end
end
