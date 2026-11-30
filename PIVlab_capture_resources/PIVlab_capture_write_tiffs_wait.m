function PIVlab_capture_write_tiffs_wait(jobs)
%PIVlab_capture_write_tiffs_wait  Wait until the files of jobs = PIVlab_capture_write_tiffs(...) are written.
%
%   PIVlab_capture_write_tiffs_wait(jobs)
%
%   An error of a job (e.g. the disk is full or the folder is write protected) is raised here. jobs = []
%   (already written) returns at once.
if isempty(jobs)
    return
end
wait(jobs);
for j = 1:numel(jobs)
    if ~isempty(jobs(j).Error)
        rethrow(jobs(j).Error);
    end
end
end
