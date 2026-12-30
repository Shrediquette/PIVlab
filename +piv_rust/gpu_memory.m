function bytes = gpu_memory(s, image_size)
%GPU_MEMORY Graphics memory that the Rust version needs for one image pair.
%   s            settings struct of piv.analyze_pair
%   image_size   [rows columns]
%   About the same as memory_needed and memory_needed_fft in rust_piv/src/gpu.rs
if strcmp(s.algorithm, 'lsm')
    bytes = 76 * (image_size(1) + 20) * (image_size(2) + 20) + 320 * 2^20;
else % with a margin of one window
    margin = s.interrogationarea + 20;
    bytes = 36;
    if s.repeat == 1
        bytes = 52;
    end
    bytes = bytes * (image_size(1) + margin) * (image_size(2) + margin) + 112 * 2^20;
    if strcmp(s.algorithm, 'ensemble') % correlation matrices of all windows, 4 bytes per value
        [~, ia] = piv_rust.possible(s.algorithm, s);
        step = [double(s.step), ia(2:end) / 2];
        bytes = bytes + max(4 * (ia ./ step).^2) * image_size(1) * image_size(2);
    end
end
end
