function ok = gpu_available(use_rust)
%GPU_AVAILABLE true if MATLAB can calculate on the graphics card of this computer.
%   Needs an NVIDIA graphics card and the Parallel Computing Toolbox.
%   ok = piv.gpu_available(true): the same for the Rust version, see piv_rust.gpu_available
if nargin > 0 && use_rust
    ok = piv_rust.gpu_available;
    return
end
persistent available % the test takes a moment, the answer does not change
if isempty(available)
    available = false;
    try
        available = gpuDeviceCount('available') > 0;
    catch % no Parallel Computing Toolbox
    end
end
ok = available;
end
