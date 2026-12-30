function [window, grey_values] = realtime_settings(image_size, binning, bits)
%REALTIME_SETTINGS Interrogation areas and grey values for the displacement in the PIV preview.
%   [window, grey_values] = acquisition.realtime_settings(image_size, binning, bits)
%   window        interrogation areas in pixels of the binned image, e.g. [64 32]
%   grey_values   number of grey values of the camera per grey value of an 8 bit image
% two passes find larger displacements and are more accurate; binned images reach far enough with one pass
window = 32;
if binning == 1 && min(image_size(1:2)) >= 128
    window = [64 32];
end
grey_values = 2^bits / 256; % 1 for 8 bit
end
