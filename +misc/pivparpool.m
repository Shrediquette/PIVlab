function size = pivparpool(cmd, workers)
% number of workers (0: no pool):           pivparpool('size')
% close the pool:                           pivparpool('close')
% open a pool (see misc.parallel_workers):  pivparpool('open')
% open a pool with 2 workers:               pivparpool('open', 2)
switch cmd
    case 'size'
        pool = gcp('nocreate');
        size = 0;
        if ~isempty(pool)
            size = pool.NumWorkers;
        end
    case 'close'
        delete(gcp('nocreate'));
    case 'open'
        if nargin < 2
            workers = misc.parallel_workers;
        end
        c = parcluster('Processes');
        c.NumWorkers = workers; % only for this pool, the profile of the user is not changed
        parpool(c, workers);
    otherwise
        error('Wrong input arguments.')
end
end
