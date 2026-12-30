function release_gpu
%RELEASE_GPU Gives back the memory of the graphics card that the Rust algorithms keep for the next image pair.
if piv_rust.available
    piv_rust.rust_mex('release');
end
end
