function [used, text] = gpu_status(algorithm, image_size)
%GPU_STATUS Will the PIVlab window use the graphics card for this algorithm? If not: why?
%   [used, text] = piv.gpu_status(algorithm, image_size)
%   algorithm    name of the algorithm, see piv.algorithm_names
%   image_size   [rows columns], or [] if there are no images yet
%   used         true / false
%   text         e.g. 'Graphics card: used (RTX 4070)'
used = false;
name = '';
switch algorithm
    case {'fft', 'lsm'}
        if gui.get_preference('always_processor', 0) == 1
            reason = 'switched off in the preferences';
        elseif piv.gpu_available
            used = true;
            name = matlab_card;
        elseif isempty(which('gpuDeviceCount'))
            reason = 'needs the Parallel Computing Toolbox';
        else
            reason = 'needs a supported NVIDIA card';
        end
    case {'lsm_rust', 'fft_rust'}
        [ok, name, memory, integrated] = piv.rust_gpu_available;
        needed = 0;
        if ~isempty(image_size)
            needed = piv.rust_gpu_memory(algorithm, image_size);
        end
        if gui.get_preference('always_processor', 0) == 1
            reason = 'switched off in the preferences';
        elseif integrated
            reason = 'the processor is faster';
        elseif ~ok
            reason = 'no suitable card found';
        elseif needed > 0.8 * memory
            reason = sprintf('too little memory, %.0f GB needed', ceil(needed / 0.8 / 1e9));
        else
            used = true;
        end
    otherwise
        reason = 'not possible with this algorithm';
end
% short names, so that the text fits into the panel
name = erase(name, {'NVIDIA ', 'GeForce ', '(R)', '(TM)'});
if used
    text = ['Graphics card: used (' name ')'];
else
    text = ['Graphics card: not used (' reason ')'];
end
end

function name = matlab_card
% name of the graphics card that MATLAB uses: the selected one, or the first one that is available
persistent card_name
if isempty(card_name)
    cards = gpuDeviceTable;
    k = find(cards.DeviceSelected, 1);
    if isempty(k)
        k = find(cards.DeviceAvailable, 1);
    end
    card_name = char(cards.Name(k));
end
name = card_name;
end
