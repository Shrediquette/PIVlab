function [order, slot] = realtime_frame_order(order, numbers, pc_times, camera_times)
%REALTIME_FRAME_ORDER Which frames of a triggered camera are A and which are B, also after lost frames.
%   order = acquisition.realtime_frame_order([], frame_rate)
%       new camera start. The camera waits for the trigger when the synchronizer starts, so the first frame is A.
%   [order, slot] = acquisition.realtime_frame_order(order, numbers, pc_times, camera_times)
%       next frames, without gaps between the calls.
%       numbers       frame number since the camera start (metadata.FrameNumber of getdata)
%       pc_times      arrival time of the frames (s, getdata)
%       camera_times  camera timestamps (s, acquisition.chunk_timestamps), or [] if the camera has none
%       slot          number of the trigger that made each frame: odd = A, even = B; NaN = not known
%       order.state   'ok', 'checking' (frames are late or one was lost), 'lost' (order not known anymore)
%
%   With camera timestamps, the time since the last frame gives the number of triggers exactly: the order stays
%   known when a frame is lost. Without them, frames can only arrive late, never early: after a lost frame, all
%   frames arrive at least one period late for good. A short delay of the PC is caught up again.
if isempty(order)
    order = struct('period', 1 / numbers, 'state', 'ok', 'number', 0, 'slot', 0, 'time', [], 'level', [], 'late_since', []);
    return
end
n = numel(numbers);
slot = nan(1, n);
if n == 0 || strcmp(order.state, 'lost')
    return
end
if ~isequal(double(numbers(:)'), order.number + (1:n)) % frames were taken out of the memory somewhere else
    order.state = 'lost';
    return
end
order.number = order.number + n;
if ~isempty(camera_times)
    for i = 1:n
        steps = 1;
        if ~isempty(order.time)
            exact = (camera_times(i) - order.time) / order.period;
            steps = round(exact);
            if steps < 1 || abs(exact - steps) > 0.1 + 0.001 * steps || steps > 200
                order.state = 'lost'; % not the frame rate of the trigger, e.g. the synchronizer was started again
                return
            end
        end
        order.slot = order.slot + steps;
        order.time = camera_times(i);
        slot(i) = order.slot;
    end
    return
end
%% no camera timestamps: arrival times
slot = order.slot + (1:n);
order.slot = order.slot + n;
delay = pc_times(:)' - (slot - 1) * order.period;
delay = cummin(delay, 'reverse'); % smallest delay of this frame and all frames after it: a lost frame delays them all
now = pc_times(n);
if isempty(order.level)
    order.level = delay(1);
elseif isempty(order.late_since) % the clocks differ a little (0.05 % were measured): the level may rise slowly
    order.level = min(order.level + 1e-3 * max(0, now - order.time), delay(1));
end
order.time = now;
late = delay - order.level > 0.5 * order.period;
slot(late) = NaN;
order.state = 'ok';
if ~late(n)
    order.late_since = [];
elseif isempty(order.late_since)
    order.late_since = now;
elseif now - order.late_since > 5
    order.state = 'lost';
elseif now - order.late_since > 0.5
    order.state = 'checking';
end
end
