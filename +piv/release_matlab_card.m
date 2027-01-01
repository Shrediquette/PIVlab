function released = release_matlab_card
%RELEASE_MATLAB_CARD Give back the graphics memory that MATLAB keeps after a calculation on the graphics card.
%   released = piv.release_matlab_card   true if MATLAB has used the graphics card before
%   MATLAB keeps 1 to 3 GB for its next calculation. Meanwhile, the workers with the Rust version have too little
%   memory (see piv_rust.gpu_workers). Variables on the graphics card are not changed.
released = false;
if ~piv.gpu_available
    return
end
try
    cards = gpuDeviceTable; % gpuDevice would start the graphics card if it is not used yet
    if any(cards.DeviceSelected)
        card = gpuDevice;
        policy = card.CachePolicy;
        card.CachePolicy = 'minimum';
        card.CachePolicy = policy;
        released = true;
    end
catch % older MATLAB version
end
end
