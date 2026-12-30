function [ok, ia] = rust_fft_possible(s)
%RUST_FFT_POSSIBLE Can the Rust version calculate a multipass FFT analysis with these settings?
%   [ok, ia] = piv.rust_fft_possible(s)
%   s    struct with the settings, names as in piv.piv_FFTmulti or in piv.analyze_pair
%   ia   window size of every pass
%   Not possible: uncertainty, correlation matrices, odd window sizes, windows that are larger than in the first pass.
if isfield(s, 'do_pad'), s.do_linear_correlation = s.do_pad; end
sizes = double([s.interrogationarea s.int2 s.int3 s.int4]);
ia = [sizes(1) round(sizes(2:s.passes) / 2) * 2];
ok = piv.rust_available && s.compute_uncertainty ~= 1 && s.do_correlation_matrices ~= 1 ...
    && all(mod(ia, 2) == 0) && min(ia) >= 4 && max(ia) == ia(1) ...
    && mod(s.step, 1) == 0 && s.step >= 1 && s.step <= ia(1) ...
    && (s.repeat ~= 1 || s.do_linear_correlation == 1) && (s.repeat_last_pass ~= 1 || s.passes > 1);
end
