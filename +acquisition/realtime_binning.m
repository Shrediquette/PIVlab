function b = realtime_binning(b, value, fast)
%REALTIME_BINNING Binning (1, 2 or 4) for the displacement calculation in the PIV preview.
%   b = acquisition.realtime_binning([], image_size, fast)   start value: the smallest binning that leaves at
%                       most 7 megapixels (fast = 1: Rust or graphics card) or 1.7 megapixels (MATLAB on the
%                       processor), from the image size only
%   b = acquisition.realtime_binning(b, duration)   after every result, with its calculation time in s:
%                       more binning when two results in a row took longer than 0.2 s, less binning when it would
%                       clearly be fast enough
%   b   struct: value = binning to use, plus the counters. A binning that was too slow is not used again.
if isempty(b)
    limit = 1.7e6;
    if fast == 1
        limit = 7e6;
    end
    b = struct('value', 1, 'slow', 0, 'fast', 0, 'smallest', 1);
    while b.value < 4 && prod(value(1:2)) / b.value^2 > limit
        b.value = b.value * 2;
    end
    return
end
if value > 0.2
    b.slow = b.slow + 1;
else
    b.slow = 0;
end
effort = 4; % half the binning: 4 x more pixels ...
if b.value == 2
    effort = 8; % ... and a second pass
end
if b.value > b.smallest && value * effort < 0.12
    b.fast = b.fast + 1;
else
    b.fast = 0;
end
if b.slow >= 2 && b.value < 4
    b.value = b.value * 2;
    b.smallest = b.value;
    b.slow = 0;
elseif b.fast >= 10
    b.value = b.value / 2;
    b.fast = 0;
end
end
