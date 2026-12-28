function found = constant_areas(image, ia)
%CONSTANT_AREAS Can an interrogation area contain only one grey value?
%   found = piv.constant_areas(image, ia)
%   ia   smallest interrogation area in pixels
%   Fast check of the whole image before the analysis: every interrogation area contains at least one complete block
%   of about half its size. Without a constant block, the windows do not have to be checked.
n = max(1, floor((double(ia) + 1) / 2));
h = floor(size(image, 1) / n) * n;
w = floor(size(image, 2) / n) * n;
blocks = reshape(image(1:h, 1:w), n, []);
lowest = reshape(min(blocks, [], 1), h / n, n, []); % columns of a block
highest = reshape(max(blocks, [], 1), h / n, n, []);
found = any(min(lowest, [], 2) == max(highest, [], 2), 'all');
end
