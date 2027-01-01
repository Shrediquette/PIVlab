function set_parallel_workers(workers)
%SET_PARALLEL_WORKERS Remember the number of parallel workers for misc.parallel_workers.
% The automatic number is not stored: it stays automatic.
[~, automatic] = misc.parallel_workers;
if workers == automatic
    workers = [];
end
gui.set_preference('parallel_workers', workers)
end
