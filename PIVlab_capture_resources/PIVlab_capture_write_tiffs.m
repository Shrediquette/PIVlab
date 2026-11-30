function jobs = PIVlab_capture_write_tiffs(images, filenames, multiplier, frames)
%PIVlab_capture_write_tiffs  Save several camera frames as uncompressed TIFF files at the same time.
%
%   PIVlab_capture_write_tiffs(images, filenames, multiplier, frames)
%       returns when all files are written
%   jobs = PIVlab_capture_write_tiffs(...)
%       returns at once, the files are written in the background; PIVlab_capture_write_tiffs_wait(jobs)
%       waits until they are written
%
%   images      rows x cols x 1 x m (uint8 or uint16), e.g. the frames from getdata
%   filenames   cell array with n full paths
%   multiplier  optional: every frame is multiplied with it before saving (e.g. 16 or 64: 12 or 10 bit data
%               with the full 16 bit range); default 1
%   frames      optional: the n frame numbers in images that are saved (filenames{i} = frame frames(i));
%               default 1:n
%
%   The files are written with PIVlab_capture_write_tiff on the workers of backgroundPool (threads of this
%   MATLAB, no pool has to be started; fopen / fwrite work on thread workers, imwrite does not). One job per
%   worker: it gets all frames (threads share them, no copy) and the numbers of its frames, and takes them
%   out and multiplies them itself, so that the MATLAB main thread is not the limit.
%   Without backgroundPool (e.g. older MATLAB or a compiled PIVlab without it), the files are written one
%   after the other before this function returns.
n = numel(filenames);
if nargin < 3 || isempty(multiplier)
    multiplier = 1;
end
if nargin < 4 || isempty(frames)
    frames = 1:n;
end
jobs = [];
try
    pool = backgroundPool;
catch
    pool = [];
end
if isempty(pool)
    write_frames(images, frames, filenames, multiplier);
    return
end
n_jobs = min(n, pool.NumWorkers);
for j = 1:n_jobs
    mine = j:n_jobs:n; % every n_jobs-th file: all jobs end at about the same time
    if j == 1
        jobs = parfeval(pool, @write_frames, 0, images, frames(mine), filenames(mine), multiplier);
    else
        jobs(j) = parfeval(pool, @write_frames, 0, images, frames(mine), filenames(mine), multiplier); %#ok<AGROW> at most NumWorkers jobs
    end
end
if nargout == 0
    PIVlab_capture_write_tiffs_wait(jobs);
end
end

function write_frames(images, frames, filenames, multiplier)
for i = 1:numel(frames)
    if multiplier == 1
        PIVlab_capture_write_tiff(images(:,:,1,frames(i)), filenames{i});
    else
        PIVlab_capture_write_tiff(images(:,:,1,frames(i))*multiplier, filenames{i});
    end
end
end
