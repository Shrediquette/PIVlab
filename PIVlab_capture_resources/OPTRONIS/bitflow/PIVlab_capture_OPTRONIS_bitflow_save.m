function [OutputError, actually_saved_images] = PIVlab_capture_OPTRONIS_bitflow_save(OPTRONIS_vid,nr_of_images,ImagePath,frame_nr_display,bitmode)
% Save the recorded OPTRONIS Cyclone frames (BitFlow grabber) as _A/_B image pairs: one camera into the
% project folder, both cameras of a stereo setup into its subfolders cam1 and cam2 (acquisition.capture_folders).
% OPTRONIS_vid: cell array with one videoinput per camera. Stereo: both cameras get the same triggers, so
% pair k of camera 1 belongs to pair k of camera 2; the image counter check is done per camera.
fix_Optronis_skipped_frame=0;
if ~iscell(OPTRONIS_vid)
    OPTRONIS_vid = {OPTRONIS_vid};
end
n_cameras = numel(OPTRONIS_vid);
if bitmode==8
    bitmultiplicator=1;
elseif bitmode==10
    bitmultiplicator = 64; %bring 10bit data to 16 bits full histogram
end
acquired = zeros(1,n_cameras);
for k=1:n_cameras
    OPTRONIS_src = getselectedsource(OPTRONIS_vid{k});
    OPTRONIS_src.BFGTLNodeName     = 'EnableFan';
    OPTRONIS_src.BFGTLNodeValueStr = 'On';
    acquired(k) = OPTRONIS_vid{k}.FramesAcquired;
end
hgui=getappdata(0,'hgui');
OutputError=0;
OPTRONIS_frames_to_capture = nr_of_images*2+fix_Optronis_skipped_frame;
do_save_frames=0;
if getappdata(hgui,'cancel_capture') ~=1
    do_save_frames=OPTRONIS_frames_to_capture;
else
    if min(acquired) > 4
        selec = gui.custom_msgbox('quest',getappdata(0,'hgui'),'Recording cancelled','Recording cancelled. Save acquired images?','modal',{'Yes','No'},'No');
        if strcmpi(selec,'Yes')
            do_save_frames = (floor(min(acquired)/2))*2-2;
            gui.put('cancel_capture',0);
        end
    end
end
actually_saved_images=0;
if do_save_frames > 0
    folders = acquisition.capture_folders(ImagePath,n_cameras);
    OPTRONIS_counter = gui.camera_setting('OPTRONIS_counter');
    if isempty(OPTRONIS_counter)
        OPTRONIS_counter=0;
    end
    for k=1:n_cameras
        if ~exist(folders{k},'dir')
            mkdir(folders{k});
        end
        if fix_Optronis_skipped_frame > 0
            getdata(OPTRONIS_vid{k},fix_Optronis_skipped_frame); %discarded
        end
    end
    %The frames are taken from RAM in blocks, camera after camera (getdata removes them from the buffer): only
    %one block is copied in RAM at a time. Abort stops between two blocks, so all cameras keep the same number
    %of image pairs.
    do_save_frames = do_save_frames - fix_Optronis_skipped_frame;
    block = 100; %frames, even (A/B)
    timestamps = cell(1,n_cameras); %microsecond counter of every saved frame (image counter / stamp on)
    starttime=tic;
    cntr=0; %saved image pairs per camera
    aborted=false;
    for first_frame=1:block:do_save_frames
        if getappdata(hgui,'cancel_capture') == 1 %Abort pressed while saving
            aborted=true;
            break
        end
        n_frames = min(block,do_save_frames-first_frame+1);
        for k=1:n_cameras
            OPTRONIS_data = getdata(OPTRONIS_vid{k},n_frames);
            if OPTRONIS_counter == 1
                stamps = zeros(n_frames,1);
                for f=1:n_frames
                    stamps(f) = extractOptronisMetadata(OPTRONIS_data(1,1:5,:,f)*bitmultiplicator).MicrosecondCounter;
                end
                timestamps{k} = [timestamps{k}; stamps];
            end
            pair = cntr;
            for image_save_number=1:2:n_frames
                imgA_path=fullfile(folders{k},['PIVlab_' sprintf('%4.4d',pair) '_A.tif']);
                imgB_path=fullfile(folders{k},['PIVlab_' sprintf('%4.4d',pair) '_B.tif']);
                imwrite(OPTRONIS_data(:,:,:,image_save_number)*bitmultiplicator,imgA_path,'compression','none');
                imwrite(OPTRONIS_data(:,:,:,image_save_number+1)*bitmultiplicator,imgB_path,'compression','none');
                pair=pair+1;
            end
            if n_cameras == 1
                set(frame_nr_display,'String',['Saving images to disk: image pair ' num2str(pair) ' of ' num2str(do_save_frames/2)]);
            else
                set(frame_nr_display,'String',['Saving images to disk: camera ' int2str(k) ', image pair ' num2str(pair) ' of ' num2str(do_save_frames/2)]);
            end
            drawnow limitrate; %also processes the Abort button
        end
        cntr = cntr + n_frames/2;
    end
    clear OPTRONIS_data
    for k=1:n_cameras
        flushdata(OPTRONIS_vid{k}); %frames that are not saved (2 extra frames per camera, or after Abort)
    end
    actually_saved_images=cntr;
    if cntr > 0
        disp([num2str(toc(starttime)/(cntr*n_cameras) *1000) ' ms/image pair'])
    end
    if aborted
        message = ['Saving aborted: ' int2str(cntr) ' of ' int2str(do_save_frames/2) ' image pairs were saved.'];
        disp(message)
        set(frame_nr_display,'String',message);
    elseif OPTRONIS_counter == 1
        for k=1:n_cameras
            if n_cameras > 1
                disp(['Camera ' int2str(k) ':'])
            end
            check_timestamps(timestamps{k},OPTRONIS_vid{k},nr_of_images);
        end
    end
end

function check_timestamps(timestamp,OPTRONIS_vid,nr_of_images)
%time between the frames from the microsecond counter in the image header (image counter / stamp on)
OPTRONIS_src = getselectedsource(OPTRONIS_vid);
OPTRONIS_src.BFGTLNodeName = 'AcquisitionFrameRate';
setpoint_delta_t=1/str2double(OPTRONIS_src.BFGTLNodeValueStr)*1000^2;
%the microsecond counter in the image header has 24 bits and wraps around every 2^24 us = 16.78 s: unwrap it
diff_timestamps=diff(timestamp);
wrapped=diff_timestamps < -2^23;
diff_timestamps(wrapped)=diff_timestamps(wrapped) + 2^24;
timestamp=timestamp(1) + [0; cumsum(diff_timestamps)];
outliers=find(abs(diff_timestamps)>100000);
diff_timestamps(outliers)=nan;
error_delta_t=abs(diff_timestamps-setpoint_delta_t);
disp('Image timestamps in microseconds (exposure starts):')
disp(['Mean delta t = ' num2str(mean(diff_timestamps,'omitnan'))])
disp(['Max delta t = ' num2str(max(diff_timestamps,[],'omitnan'))])
disp(['Min delta t = ' num2str(min(diff_timestamps,[],'omitnan'))])
disp(['Nr of wrong delta t = ' num2str(numel(find(error_delta_t>=20)))])
disp(['Nr of outliers (most likely bad counter encoding / decoding) = ' num2str(numel(outliers))])
disp(['Duration of recording = ' num2str(round((timestamp(end) - timestamp(1))/1000^2,2)) ' s. (should be '       num2str(round(setpoint_delta_t / 1000^2* nr_of_images*2,2)) ' s)'])
if numel(outliers) > 0
    disp('Outlier image nr = ')
    disp(num2str(outliers/2))
end
if numel(find(error_delta_t>=20)) > 0
    disp('')
    disp('Warning: Matlab might have skipped frames during acquisition.')
    disp('There is an issue with Matlab not being able to capture data fast enough.')
    disp('Double check that the grabber is in a PCie Gen3 x8 slot. Slower interfaces are not supported.')
    disp('Until Mathworks found a solution, we recommend to reduce the frame rate.')
    disp('Please check that frame pairs do not have missing images.')
end
