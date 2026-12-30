function bytes = rust_gpu_memory(image_size)
%RUST_GPU_MEMORY Graphics memory that piv.piv_FFTlsm_rust needs for one image pair.
%   The same as memory_needed in rust_piv/src/gpu_lsm.rs
bytes = 76 * (image_size(1) + 20) * (image_size(2) + 20) + 2^28;
end
