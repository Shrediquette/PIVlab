function vectors = speed_vectors(src, s)
%SPEED_VECTORS Number of vectors of one image pair, for misc.speed_test.
%   src   see misc.speed_images
%   s     see misc.speed_settings
A = import.read_frame(src, 1, src.cam, src.background);
B = import.read_frame(src, 2, src.cam, src.background);
r = piv.analyze_pair(A, B, [], s);
vectors = numel(r.u);
end
