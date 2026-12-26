function big = enlarge_image(img)
%ENLARGE_IMAGE Enlarge an image to twice its size, for piv.sample_enlarged.
%   Image deformation with sub-pixel accuracy in two steps: the image is enlarged once with a sharp filter
%   (Lanczos, 8 pixels), then piv.sample_enlarged reads it with MATLAB's fast cubic interpolation. This is
%   as accurate as interp2 with 'spline', but much faster. Works also with gpuArray.
[h, w] = size(img);
p = 10; % margin, mirrored image (the same number is used in piv.sample_enlarged)
c = img([p+1:-1:2, 1:h, h-1:-1:h-p], [p+1:-1:2, 1:w, w-1:-1:w-p]);
x = (-3.5:3.5); % distance of the 8 pixels around a half position
k = sin(pi*x) ./ (pi*x) .* sin(pi*x/4) ./ (pi*x/4);
k = cast([k / sum(k), 0], 'like', img);
[H, W] = size(c);
big = zeros(2*H, 2*W, 'like', img);
right = conv2(1, k, c, 'same');
big(1:2:end, 1:2:end) = c;
big(1:2:end, 2:2:end) = right;
big(2:2:end, 1:2:end) = conv2(k, 1, c, 'same');
big(2:2:end, 2:2:end) = conv2(k, 1, right, 'same');
end
