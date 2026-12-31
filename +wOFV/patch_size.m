function M = patch_size(wanted, image_size)
%PATCH_SIZE Size of the patches of the optical flow in pixels.
%   wanted       64, 128, 256, ... px, [] = as large as possible
%   image_size   [rows columns] of the analysed area. The patches must fit into it, a result below 64 px is not usable
M = min(2048, 2^floor(log2(min(image_size(1:2)))));
if ~isempty(wanted)
    M = min(max(wanted, 64), M);
end
end
