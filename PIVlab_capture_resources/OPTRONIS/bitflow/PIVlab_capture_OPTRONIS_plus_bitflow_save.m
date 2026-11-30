function [OutputError, actually_saved_images] = PIVlab_capture_OPTRONIS_plus_bitflow_save(OPTRONIS_vid,nr_of_images,ImagePath,frame_nr_display,bitmode)
if bitmode==8
    bitmultiplicator=1;
elseif bitmode==10
    bitmultiplicator = 64; %bring 10bit data to 16 bits full histogram
end
OPTRONIS_src = getselectedsource(OPTRONIS_vid);
OPTRONIS_src.BFGTLNodeName     = 'OptrEnableFan'; %CyclonePlus name
OPTRONIS_src.BFGTLNodeValueStr = 'On';
OutputError=0;
actually_saved_images=0;
do_save_frames = PIVlab_capture_OPTRONIS_frames_to_save(OPTRONIS_vid,nr_of_images);
if do_save_frames > 0
    read_timestamps = isequal(gui.camera_setting('OPTRONIS_counter'),1);
    [actually_saved_images, timestamps] = PIVlab_capture_OPTRONIS_save_blocks(OPTRONIS_vid,do_save_frames,ImagePath,frame_nr_display,bitmultiplicator,false,read_timestamps);
    if read_timestamps
        %AcquisitionFrameRate can not be read in trigger mode, frame rate is stored in PIVlab_capture_OPTRONIS_plus_bitflow_synced_start
        PIVlab_capture_OPTRONIS_check_timestamps(timestamps{1},OPTRONIS_vid.UserData.frame_rate,nr_of_images);
    end
end
