function bytes = gpu_memory(s, image_size)
%GPU_MEMORY Graphics memory that the Rust version needs for one image pair.
%   s            settings struct of piv.analyze_pair
%   image_size   [rows columns]
%   Large images are calculated in parts if several workers use the card (run.m). About the same as memory_needed and memory_needed_fft in rust_piv/src/gpu.rs, and flow_memory in wofv_card.rs
if strcmp(s.algorithm, 'lsm')
    sizes = [s.interrogationarea, s.int2, s.int3, s.int4];
    last = sizes(s.passes);
    smallest = image_size(1) * max(s.interrogationarea + 60, 3.5 * last + 60); % at least one column of vectors
    pixels = min((image_size(1) + 20) * (image_size(2) + 20), max(2.5e6, smallest)); % larger images in parts, see IMAGE_PART in gpu.rs
    bytes = 76 * pixels + 150 * 2^20;
elseif strcmp(s.algorithm, 'ofv') % several patches at the same time, not more than 1 GB
    M = wOFV.patch_size(s.ofv.patch_size, image_size);
    patches = prod(ceil(image_size(1:2) / (0.8 * M)));
    one = 110 * (M + 3)^2;
    bytes = one * max(1, min(patches, floor(1e9 / one)));
else % with a margin of one window
    margin = s.interrogationarea + 20;
    bytes = 36;
    if s.repeat == 1
        bytes = 52;
    end
    pixels = (image_size(1) + margin) * (image_size(2) + margin);
    if strcmp(s.algorithm, 'fft') % larger images are calculated in parts, see IMAGE_PART in gpu.rs
        smallest = (image_size(1) + margin) * 2 * margin; % at least one column of windows
        pixels = min(pixels, max(2.5e6, smallest));
    end
    bytes = bytes * pixels + 144 * 2^20;
    if strcmp(s.algorithm, 'ensemble') % correlation matrices of all windows, 4 bytes per value
        [~, ia] = piv_rust.possible(s.algorithm, s);
        step = [double(s.step), ia(2:end) / 2];
        bytes = bytes + max(4 * (ia ./ step).^2) * image_size(1) * image_size(2);
    end
end
end
