function job = live_start(A, B, binning, use_gpu, bits)
%LIVE_START Starts the calculation of an image pair for the PIV preview, in the background. Returns at once.
%   job = piv_rust.live_start(A, B, binning, use_gpu, bits)   inputs: see acquisition.realtime_calculate
%   Result: piv_rust.live_result(job, ...). A calculation that is still running is given up.
job.binning = binning;
[job.window, grey_values] = acquisition.realtime_settings(size(A), binning, bits);
piv_rust.rust_mex('live start', A, B, binning, grey_values, job.window, double(use_gpu == 1 && piv_rust.gpu_available));
end
