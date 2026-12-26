function out = sample_enlarged(big, image_size, xq, yq)
%SAMPLE_ENLARGED Grey values of an image at the positions xq, yq (in pixels of the original image).
%   big = piv.enlarge_image(img), image_size = size(img). Positions outside of the image: value at its edge.
p = 10; % margin of piv.enlarge_image
xq = min(max(xq, 1), image_size(2)) + p;
yq = min(max(yq, 1), image_size(1)) + p;
out = interp2(big, 2*xq - 1, 2*yq - 1, 'cubic');
end
