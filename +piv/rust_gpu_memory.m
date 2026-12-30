function bytes = rust_gpu_memory(algorithm, image_size)
%RUST_GPU_MEMORY Graphics memory that a Rust algorithm ('lsm_rust' or 'fft_rust') needs for one image pair.
%   About the same as memory_needed and memory_needed_fft in rust_piv/src/gpu.rs
pixels = (image_size(1) + 20) * (image_size(2) + 20);
if strcmp(algorithm, 'lsm_rust')
    bytes = 76 * pixels + 2^28;
else % with a margin of one window, "Correlation robustness" = Extreme needs 52 instead of 36 bytes per pixel
    bytes = 52 * (image_size(1) + 150) * (image_size(2) + 150) + 2^25;
end
end
