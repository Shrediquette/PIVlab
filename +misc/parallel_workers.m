function [workers, automatic, cores] = parallel_workers
%PARALLEL_WORKERS How many parallel workers does PIVlab use on this computer?
%   [workers, automatic, cores] = misc.parallel_workers
%   workers     the number chosen by the user (preference 'parallel_workers'), else the automatic number
%   automatic   number of physical cores, limited by the memory
%   cores       number of physical cores: the largest possible number
% The number of workers in the 'Processes' profile of MATLAB is not used: the compiled PIVlab contains the
% profile of the computer on which it was compiled.
cores = max(2, feature('numcores'));
automatic = misc.automatic_workers(cores, total_memory);
workers = gui.get_preference('parallel_workers', []);
if isempty(workers) || ~isnumeric(workers) || ~isscalar(workers) || ~isfinite(workers)
    workers = automatic;
end
workers = min(max(2, round(workers)), cores);
end

function gigabytes = total_memory
gigabytes = NaN; % unknown
if ispc
    [~, m] = memory;
    gigabytes = m.PhysicalMemory.Total / 2^30;
end
end
