function [image1, image2] = prepare_pair(common, i)
%PREPARE_PAIR Read and pre-process image pair i on a parallel worker (used by piv.analyze_pairs_gpu).
%   common: parallel.pool.Constant with the fields src, cam, bg and s (see import.read_frame, piv.prepare_image)
c = common.Value;
image1 = piv.prepare_image(import.read_frame(c.src, 2*i-1, c.cam, c.bg), c.s);
image2 = piv.prepare_image(import.read_frame(c.src, 2*i, c.cam, c.bg), c.s);
end
