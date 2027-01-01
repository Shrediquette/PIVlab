function workers = automatic_workers(cores, gigabytes)
%AUTOMATIC_WORKERS Good number of parallel workers for a computer (see misc.parallel_workers)
%   cores       number of physical cores. Efficiency cores help, too (see misc.speed_test)
%   gigabytes   total memory (NaN: unknown)
workers = cores;
% A worker needs 0.6 GB, 0.9 GB with images of 1 megapixel. 4 GB for Windows and PIVlab itself
if ~isnan(gigabytes)
    workers = min(workers, floor(gigabytes - 4));
end
workers = max(2, workers);
end
