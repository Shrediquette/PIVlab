function a = clear_constant_windows(a, b)
%CLEAR_CONSTANT_WINDOWS No vector for interrogation areas with only one grey value.
%   a = piv.clear_constant_windows(a, b)
%   a, b   interrogation areas of image 1 and image 2 (ia x ia x number of windows)
%   Without structure in a or b, the correlation consists of rounding errors, which look like a peak. a = 0 makes the
%   correlation exactly 0: no peak, no vector.
a = a .* (has_structure(a) & has_structure(b));
end

function ok = has_structure(windows)
highest = max(windows, [], [1 2]);
lowest = min(windows, [], [1 2]);
ok = highest - lowest > 1e-6 * max(abs(highest), abs(lowest)); % image 2 was interpolated: rounding errors
end
