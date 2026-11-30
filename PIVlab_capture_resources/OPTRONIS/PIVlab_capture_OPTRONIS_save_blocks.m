function [saved_pairs, timestamps] = PIVlab_capture_OPTRONIS_save_blocks(OPTRONIS_vid, do_save_frames, folders, frame_nr_display, bitmultiplicator, check_skipped_frame, read_timestamps)
%PIVLAB_CAPTURE_OPTRONIS_SAVE_BLOCKS Saves the recorded frames of OPTRONIS cameras as _A/_B image pairs.
%   [saved_pairs, timestamps] = PIVlab_capture_OPTRONIS_save_blocks(OPTRONIS_vid, do_save_frames, folders,
%       frame_nr_display, bitmultiplicator, check_skipped_frame, read_timestamps)
%   OPTRONIS_vid: videoinput, or cell array with one videoinput per camera (stereo); folders: folder, or cell
%   array with one folder per camera (acquisition.capture_folders). Stereo: both cameras get the same triggers,
%   so pair k of camera 1 belongs to pair k of camera 2.
%   The frames are taken from RAM in blocks (PIVlab_capture_save_block_frames), camera after camera; getdata
%   removes them from the buffer. Each block is written in the background while the next one is taken
%   (PIVlab_capture_write_pairs): about two blocks are copied in RAM. Abort stops between two blocks, so all
%   cameras keep the same number of image pairs. The frames not saved are flushed at the end.
%   do_save_frames      number of frames to save per camera (even); the recording has 2 more
%   check_skipped_frame true: remove the first frame when the camera did not start properly (first block)
%   read_timestamps     true: timestamps{k} = microsecond counter of every saved frame of camera k (image counter
%                       / stamp on); empty after Abort
if ~iscell(OPTRONIS_vid)
    OPTRONIS_vid = {OPTRONIS_vid};
end
if ~iscell(folders)
    folders = {folders};
end
n_cameras = numel(OPTRONIS_vid);
hgui = getappdata(0, 'hgui');
block = PIVlab_capture_save_block_frames;
timestamps = cell(1, n_cameras);
saved_pairs = 0;
aborted = false;
jobs = []; %files of the previous block, written in the background while the next block is taken from RAM
starttime = tic;
for first_frame = 1:block:do_save_frames
    if getappdata(hgui, 'cancel_capture') == 1 %Abort pressed while saving
        aborted = true;
        break
    end
    n_frames = min(block, do_save_frames - first_frame + 1);
    for k = 1:n_cameras
        OPTRONIS_data = getdata(OPTRONIS_vid{k}, n_frames);
        if first_frame == 1 && check_skipped_frame && first_frame_skipped(OPTRONIS_data)
            disp('First frame removed. Bug fix for OPTRONIS and Mathworks (not for PIVlab...!)')
            OPTRONIS_data = cat(4, OPTRONIS_data(:,:,:,2:end), getdata(OPTRONIS_vid{k}, 1)); %the next blocks follow on
        end
        if read_timestamps
            stamps = zeros(n_frames, 1);
            for f = 1:n_frames
                stamps(f) = extractOptronisMetadata(OPTRONIS_data(1,1:5,:,f)*bitmultiplicator).MicrosecondCounter;
            end
            timestamps{k} = [timestamps{k}; stamps];
        end
        jobs = PIVlab_capture_write_pairs(OPTRONIS_data, folders{k}, saved_pairs, 1:2:n_frames, bitmultiplicator, jobs);
        pair = saved_pairs + n_frames/2;
        if n_cameras == 1
            set(frame_nr_display, 'String', ['Saving images to disk: image pair ' num2str(pair) ' of ' num2str(do_save_frames/2)]);
        else
            set(frame_nr_display, 'String', ['Saving images to disk: camera ' int2str(k) ', image pair ' num2str(pair) ' of ' num2str(do_save_frames/2)]);
        end
        drawnow limitrate; %also processes the Abort button
    end
    saved_pairs = saved_pairs + n_frames/2;
end
PIVlab_capture_write_tiffs_wait(jobs); %the last block
clear OPTRONIS_data jobs %the jobs also hold the last block
for k = 1:n_cameras
    flushdata(OPTRONIS_vid{k}); %frames that are not saved (the 2 extra frames, or after Abort)
end
if saved_pairs > 0
    disp([num2str(toc(starttime)/(saved_pairs*n_cameras) *1000) ' ms/image pair'])
end
if aborted
    message = ['Saving aborted: ' int2str(saved_pairs) ' of ' int2str(do_save_frames/2) ' image pairs were saved.'];
    disp(message)
    set(frame_nr_display, 'String', message);
    timestamps = cell(1, n_cameras); %incomplete: no timestamp check
end
end

function skipped = first_frame_skipped(OPTRONIS_data)
% There are a number of bugs with the OPTRONIS cameras and Matlabs IMAQ toolbox. If the camera did not start
% properly, the first frame does not belong to the following one: then A and B of a pair correlate less than
% B with the next A. Checked with up to 30 pairs of the first block, every 4th pixel (enough for a correlation).
skipped = false;
n = size(OPTRONIS_data, 4);
if n < 10
    disp('Automatic bug fix for skipped frame could not be run, needs to have at least 5 image pairs')
    return
end
last = min(n, 61) - 2;
corr_A = zeros(1, numel(1:2:last));
corr_B = corr_A;
cntr = 1;
for i = 1:2:last
    corr_A(cntr) = corr2(OPTRONIS_data(1:4:end,1:4:end,1,i), OPTRONIS_data(1:4:end,1:4:end,1,i+1));
    corr_B(cntr) = corr2(OPTRONIS_data(1:4:end,1:4:end,1,i+1), OPTRONIS_data(1:4:end,1:4:end,1,i+2));
    cntr = cntr + 1;
end
skipped = mean(corr_B, 'omitnan') > mean(corr_A, 'omitnan');
end
