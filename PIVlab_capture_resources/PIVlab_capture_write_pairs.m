function jobs = PIVlab_capture_write_pairs(images, folder, first_pair, a_frames, multiplier, previous_jobs)
%PIVlab_capture_write_pairs  Save image pairs of a recording as PIVlab_0000_A.tif / PIVlab_0000_B.tif ...
%
%   jobs = PIVlab_capture_write_pairs(images, folder, first_pair, a_frames, multiplier, previous_jobs)
%
%   images         rows x cols x 1 x m camera frames (uint8 or uint16)
%   folder         where the files are saved (one camera: the project folder; stereo: cam1 / cam2,
%                  acquisition.capture_folders)
%   first_pair     number of the first pair in the file names (0 = PIVlab_0000_A.tif)
%   a_frames       frame numbers in images of the A images; B = the next frame
%   multiplier     every frame is multiplied with it (12 / 10 bit data -> 16 bit range); 1 = as it is
%   previous_jobs  optional: jobs of the previous call, waited for before this call returns
%   jobs           the files of this call are written in the background (PIVlab_capture_write_tiffs):
%                  PIVlab_capture_write_tiffs_wait(jobs) after the last call
%
%   The next block can be taken from the camera buffer or prepared while this one is written; at most two
%   blocks are in RAM.
if nargin < 6
    previous_jobs = [];
end
n_pairs = numel(a_frames);
frames = zeros(1, 2*n_pairs);
frames(1:2:end) = a_frames;
frames(2:2:end) = a_frames + 1;
filenames = cell(1, 2*n_pairs);
for i = 1:n_pairs
    filenames{2*i-1} = fullfile(folder, ['PIVlab_' sprintf('%4.4d', first_pair+i-1) '_A.tif']);
    filenames{2*i} = fullfile(folder, ['PIVlab_' sprintf('%4.4d', first_pair+i-1) '_B.tif']);
end
jobs = PIVlab_capture_write_tiffs(images, filenames, multiplier, frames);
PIVlab_capture_write_tiffs_wait(previous_jobs);
end
