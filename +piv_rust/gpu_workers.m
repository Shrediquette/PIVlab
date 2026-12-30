function n = gpu_workers(s, image_size)
%GPU_WORKERS How many parallel workers can use the graphics card at the same time?
%   n = piv_rust.gpu_workers(s, image_size)
%   s            settings struct of piv.analyze_pair
%   image_size   [rows columns]
%   n            0: only one MATLAB should use the graphics card, see piv.analyze_pairs_gpu
n = 0;
[ok, ~, memory] = piv_rust.gpu_available;
pool = gcp('nocreate');
if ~ok || isempty(pool)
    return
end
% other programs use the graphics card, too. If its memory is full, everything gets very slow
piv_rust.release_gpu
free = piv_rust.rust_mex('free memory') - 0.1 * memory;
n = min([pool.NumWorkers, 12, floor(free / (piv_rust.gpu_memory(s.algorithm, image_size) + 1e8))]); % more than 12 are not faster
if n < 4 % large images: one MATLAB is faster, if the others prepare the images
    n = 0;
end
end
