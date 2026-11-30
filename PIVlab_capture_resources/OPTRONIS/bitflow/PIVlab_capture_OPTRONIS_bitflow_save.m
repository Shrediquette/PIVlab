function [OutputError, actually_saved_images] = PIVlab_capture_OPTRONIS_bitflow_save(OPTRONIS_vid,nr_of_images,ImagePath,frame_nr_display,bitmode)
% Save the recorded OPTRONIS Cyclone frames (BitFlow grabber) as _A/_B image pairs: one camera into the
% project folder, both cameras of a stereo setup into its subfolders cam1 and cam2 (acquisition.capture_folders).
% OPTRONIS_vid: cell array with one videoinput per camera. The image counter check is done per camera.
if ~iscell(OPTRONIS_vid)
    OPTRONIS_vid = {OPTRONIS_vid};
end
n_cameras = numel(OPTRONIS_vid);
if bitmode==8
    bitmultiplicator=1;
elseif bitmode==10
    bitmultiplicator = 64; %bring 10bit data to 16 bits full histogram
end
for k=1:n_cameras
    OPTRONIS_src = getselectedsource(OPTRONIS_vid{k});
    OPTRONIS_src.BFGTLNodeName     = 'EnableFan';
    OPTRONIS_src.BFGTLNodeValueStr = 'On';
end
OutputError=0;
actually_saved_images=0;
do_save_frames = PIVlab_capture_OPTRONIS_frames_to_save(OPTRONIS_vid,nr_of_images);
if do_save_frames > 0
    folders = acquisition.capture_folders(ImagePath,n_cameras);
    for k=1:n_cameras
        if ~exist(folders{k},'dir')
            mkdir(folders{k});
        end
    end
    read_timestamps = isequal(gui.camera_setting('OPTRONIS_counter'),1);
    [actually_saved_images, timestamps] = PIVlab_capture_OPTRONIS_save_blocks(OPTRONIS_vid,do_save_frames,folders,frame_nr_display,bitmultiplicator,false,read_timestamps);
    if read_timestamps
        for k=1:n_cameras
            if n_cameras > 1
                disp(['Camera ' int2str(k) ':'])
            end
            OPTRONIS_src = getselectedsource(OPTRONIS_vid{k});
            OPTRONIS_src.BFGTLNodeName = 'AcquisitionFrameRate';
            PIVlab_capture_OPTRONIS_check_timestamps(timestamps{k},str2double(OPTRONIS_src.BFGTLNodeValueStr),nr_of_images);
        end
    end
end
