function PIVlab_capture_OPTRONIS_check_timestamps(timestamp, frame_rate, nr_of_images)
%PIVLAB_CAPTURE_OPTRONIS_CHECK_TIMESTAMPS Reports the time between the recorded frames of an OPTRONIS camera.
%   PIVlab_capture_OPTRONIS_check_timestamps(timestamp, frame_rate, nr_of_images)
%   timestamp: microsecond counter in the image header of every saved frame (image counter / stamp on)
%   frame_rate: camera frame rate (frames per second); nr_of_images: image pairs of the recording
if isempty(timestamp)
    return
end
setpoint_delta_t = 1/frame_rate*1000^2;
%the microsecond counter in the image header has 24 bits and wraps around every 2^24 us = 16.78 s: unwrap it
diff_timestamps = diff(timestamp(:));
wrapped = diff_timestamps < -2^23;
diff_timestamps(wrapped) = diff_timestamps(wrapped) + 2^24;
timestamp = timestamp(1) + [0; cumsum(diff_timestamps)];
outliers = find(abs(diff_timestamps) > 100000);
diff_timestamps(outliers) = nan;
error_delta_t = abs(diff_timestamps - setpoint_delta_t);
disp('Image timestamps in microseconds (exposure starts):')
disp(['Mean delta t = ' num2str(mean(diff_timestamps,'omitnan'))])
disp(['Max delta t = ' num2str(max(diff_timestamps,[],'omitnan'))])
disp(['Min delta t = ' num2str(min(diff_timestamps,[],'omitnan'))])
disp(['Nr of wrong delta t = ' num2str(numel(find(error_delta_t>=20)))])
disp(['Nr of outliers (most likely bad counter encoding / decoding) = ' num2str(numel(outliers))])
disp(['Duration of recording = ' num2str(round((timestamp(end) - timestamp(1))/1000^2,2)) ' s. (should be ' num2str(round(setpoint_delta_t / 1000^2* nr_of_images*2,2)) ' s)'])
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
end
