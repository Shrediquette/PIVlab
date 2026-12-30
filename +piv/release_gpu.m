function release_gpu
%RELEASE_GPU Gives back the memory of the graphics card that piv.piv_FFTlsm_rust keeps for the next image pair.
if piv.rust_available
    piv.lsm_mex('release');
end
end
