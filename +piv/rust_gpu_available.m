function [ok, name, memory, integrated] = rust_gpu_available
%RUST_GPU_AVAILABLE true if the Rust version of the least squares matching can use a graphics card of this computer.
%   The graphics card and its driver must support Vulkan (NVIDIA, AMD, Intel). No toolbox is needed.
%   With several graphics cards, the one with the largest own memory is used.
%   name, memory   of this graphics card [bytes]
%   integrated     true: there is only a graphics chip without own memory, e.g. inside of the processor. It is not
%                  used, because it is slower than the processor
persistent card card_name card_memory % the answer does not change
if isempty(card)
    card = 0;
    card_name = '';
    card_memory = 0;
    if piv.rust_available
        [~, card, card_name, card_memory] = piv.lsm_mex();
    end
end
ok = card == 1;
name = card_name;
memory = card_memory;
integrated = card == 2;
end
