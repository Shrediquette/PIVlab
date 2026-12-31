function r = analyze_pair(image1, image2, mask_positions, s)
%ANALYZE_PAIR Pre-process one image pair and run the PIV analysis (no GUI needed).
%   r = piv.analyze_pair(image1, image2, mask_positions, s)
%
%   image1, image2  images as read by import.read_frame (background already subtracted)
%   mask_positions  PIVlab mask objects of this pair (cell, see mask.convert_masks_to_binary),
%                   or a logical mask image (true = masked), or [] / {} for no mask
%   s               settings struct, see piv.settings_from_gui (GUI) or pivlab.defaults (API):
%                   algorithm ('fft' | 'lsm' | 'dcc' | 'ofv'), use_gpu (not 'dcc'), use_rust (see piv.uses_rust), autolimit, minintens, maxintens, roirect,
%                   clahe, clahesize, highp, highpsize, intenscap, wienerwurst, wienerwurstsize,
%                   interrogationarea, step, subpixfinder, passes, int2, int3, int4, mask_auto,
%                   imdeform, repeat, do_pad, repeat_last_pass, delta_diff_min,
%                   compute_uncertainty, do_correlation_matrices, ofv (only 'ofv', see wOFV.analyze)
%
%   r  struct with x, y, u, v, typevector, correlation_map, u2, v2, umap
%      (the content of PIVlab's resultslist rows 1-5 and 12-15); with s.do_correlation_matrices == 1
%      also correlation_matrices and all_xy_tables (see piv.piv_FFTmulti)
%
%   Used by the GUI analysis loops (serial and parallel) and by pivlab.analyze.

r = piv.analyze_prepared_pair(piv.prepare_image(image1, s), piv.prepare_image(image2, s), mask_positions, s);
end
