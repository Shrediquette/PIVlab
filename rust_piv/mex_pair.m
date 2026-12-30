function r = mex_pair(common, i, s, gpu)
%MEX_PAIR Read, pre-process (as PIVlab) and analyse image pair i with the Rust MEX file (for matlab_mex_series.m)
[image1, image2] = piv.prepare_pair(common, i);
r = struct();
[r.x, r.y, r.u, r.v, r.typevector, r.correlation_map, r.u2, r.v2] = piv_rust(image1, image2, windows=s.windows, gpu=gpu, threads=1);
end
