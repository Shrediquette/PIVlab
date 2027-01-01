function job = release_workers
%RELEASE_WORKERS Gives back the graphics memory of all workers of the parallel pool (see piv_rust.release_gpu).
%   wait(piv_rust.release_workers)   also waits until it is done
job = parfevalOnAll(gcp('nocreate'), @piv_rust.release_gpu, 0);
end
