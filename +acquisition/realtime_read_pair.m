function [reader, A, B] = realtime_read_pair(reader, vid, wanted)
%REALTIME_READ_PAIR Newest complete image pair of a running camera; all frames are taken out of the memory.
%   reader = acquisition.realtime_read_pair([], frame_rate)     new camera start
%   [reader, A, B] = acquisition.realtime_read_pair(reader, vid, wanted)
%   wanted = false: only take the frames out of the memory, no pair is needed now
%   A, B are empty when there is no new pair, when a frame of it is not complete (acquisition.incomplete_frame) or
%   when it is not certain which frame is A (reader.order.state, acquisition.realtime_frame_order).
A = [];
B = [];
if isempty(reader)
    reader = struct('order', acquisition.realtime_frame_order([], vid), 'frames', [], 'slots', [], 'last_pair', 0);
    return
end
available = vid.FramesAvailable;
while available > 0
    n = min(available, 50); % after a pause of the loop: not all frames at once (memory)
    [data, times, metadata] = getdata(vid, n);
    available = available - n;
    [reader.order, slots] = acquisition.realtime_frame_order(reader.order, [metadata.FrameNumber], times, acquisition.chunk_timestamps(metadata));
    % keep 6 frames: a pair and the frames before it (check for incomplete frames)
    new = max(1, n - 5) : n;
    old = numel(reader.slots);
    old = max(1, old - 5 + numel(new)) : old;
    if isempty(old)
        reader.frames = data(:, :, 1, new);
    else
        reader.frames = cat(4, reader.frames(:, :, 1, old), data(:, :, 1, new));
    end
    reader.slots = [reader.slots(old), slots(new)];
end
if ~wanted
    return
end
for b = numel(reader.slots) : -1 : 2
    if reader.slots(b) <= reader.last_pair
        return
    end
    if mod(reader.slots(b), 2) == 0 && reader.slots(b - 1) == reader.slots(b) - 1 && ...
            ~acquisition.incomplete_frame(reader.frames, b) && ~acquisition.incomplete_frame(reader.frames, b - 1)
        A = reader.frames(:, :, 1, b - 1);
        B = reader.frames(:, :, 1, b);
        reader.last_pair = reader.slots(b);
        return
    end
end
end
