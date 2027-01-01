function n = gpu_workers(s, image_size, pool_size)
%GPU_WORKERS How many parallel workers can use the graphics card at the same time?
%   n = piv_rust.gpu_workers(s, image_size, pool_size)
%   s            settings struct of piv.analyze_pair
%   image_size   [rows columns]
%   pool_size    optional: use only so many workers of the pool
%   n            0: only one MATLAB should use the graphics card (always with the MATLAB version), see piv.analyze_pairs
n = 0;
[ok, ~, memory] = piv_rust.gpu_available;
pool = gcp('nocreate');
if ~ok || isempty(pool) || ~piv.uses_rust(s)
    return
end
if nargin < 3
    pool_size = pool.NumWorkers;
end
% other programs use the graphics card, too. If its memory is full, everything gets very slow
piv_rust.release_gpu
wait(piv_rust.release_workers) % they still have memory if an analysis was stopped by an error
wanted = min(pool_size, 12); % more than 12 are not faster
n = number_that_fits(s, image_size, memory, wanted);
if n < wanted && wanted >= 4 && piv.release_matlab_card
    n = number_that_fits(s, image_size, memory, wanted);
end
if n < 4 % large images: one MATLAB is faster, if the others prepare the images
    n = 0;
end
end

function n = number_that_fits(s, image_size, memory, wanted)
free = piv_rust.rust_mex('free memory') - 0.1 * memory;
n = min(wanted, floor(free / (piv_rust.gpu_memory(s, image_size) + 1e8)));
end
