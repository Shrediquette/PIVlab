function failed = graphics_card_failed(ME)
%GRAPHICS_CARD_FAILED true if this error comes from the graphics card (e.g. not enough memory): the processor can do it instead.
%   Errors of MATLAB (gpuArray) and of the Rust version (piv_rust.rust_mex)
failed = startsWith(ME.identifier, 'parallel:gpu') || strcmp(ME.identifier, 'PIVlab:graphicsCard');
end
