function [use_gpu, text] = calculation_status(s, image_size)
%CALCULATION_STATUS How will the PIVlab window calculate this analysis: Rust or MATLAB version, processor or graphics card?
%   [use_gpu, text] = piv.calculation_status(s, image_size)
%   s            settings struct, see piv.settings_from_gui
%   image_size   [rows columns], or [] if there are no images yet
%   use_gpu      true / false
%   text         two lines, e.g. 'Version: Rust' and 'Graphics card: used (RTX 4070)'
use_gpu = false;
name = '';
reason = '';
[rust, why_matlab] = piv.uses_rust(s);
has_rust_version = ismember(s.algorithm, {'fft', 'lsm'});
if rust
    version = 'Version: Rust';
elseif has_rust_version
    version = ['Version: MATLAB (' why_matlab ')'];
else
    version = 'Version: MATLAB';
end
if ~has_rust_version && ~strcmp(s.algorithm, 'ensemble')
    % never on the graphics card
elseif gui.get_preference('always_processor', 0) == 1
    reason = 'switched off';
elseif rust
    [ok, name, memory, integrated] = piv_rust.gpu_available;
    if integrated
        reason = 'too slow';
    elseif ~ok
        reason = 'no suitable card';
    elseif ~piv_rust.gpu_windows(s)
        reason = 'window sizes';
    elseif ~isempty(image_size) && piv_rust.gpu_memory(s, image_size) > 0.8 * memory
        reason = 'too little memory';
    else
        use_gpu = true;
    end
elseif piv.gpu_available
    use_gpu = true;
    name = matlab_card;
elseif isempty(which('gpuDeviceCount'))
    reason = 'toolbox missing';
else
    reason = 'no NVIDIA card';
end
% short texts: every line must fit into the panel
name = erase(name, {'NVIDIA ', 'GeForce ', '(R)', '(TM)', ' Laptop GPU', ' Generation'});
if use_gpu
    card = ['Graphics card: used (' name ')'];
elseif isempty(reason)
    card = 'Graphics card: not used';
else
    card = ['Graphics card: not used (' reason ')'];
end
text = {version; card};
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
