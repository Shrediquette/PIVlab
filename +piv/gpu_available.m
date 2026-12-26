function ok = gpu_available
%GPU_AVAILABLE true if MATLAB can calculate on the graphics card of this computer.
%   Needs an NVIDIA graphics card and the Parallel Computing Toolbox.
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
