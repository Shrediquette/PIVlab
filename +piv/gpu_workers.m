function n = gpu_workers(s, image_size)
%GPU_WORKERS How many parallel workers can use the graphics card at the same time?
%   n = piv.gpu_workers(s, image_size)
%   s            settings struct of piv.analyze_pair
%   image_size   [rows columns]
%   n            0: only one MATLAB should use the graphics card, see piv.analyze_pairs_gpu
n = 0;
if ~strcmp(s.algorithm, 'lsm_rust')
    return
end
[ok, ~, memory] = piv.rust_gpu_available;
pool = gcp('nocreate');
if ~ok || isempty(pool)
    return
end
n = min([pool.NumWorkers, 16, floor(0.8 * memory / piv.rust_gpu_memory(image_size))]); % more than 16 are slower
if n < 4 % large images: one MATLAB is faster, if the others prepare the images
    n = 0;
end
end
