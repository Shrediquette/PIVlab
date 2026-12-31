function [ok, ia, reason] = possible(algorithm, s)
%POSSIBLE Can the Rust version calculate this analysis on this computer?
%   [ok, ia, reason] = piv_rust.possible(algorithm, s)
%   algorithm  'fft' (piv.piv_FFTmulti), 'lsm' (piv.piv_FFTlsm), 'ensemble' (piv.piv_FFTensemble) or 'ofv' (wOFV.analyze)
%   s          struct with the settings, names as in these functions or as in piv.analyze_pair
%   ia         window size of every pass
%   reason     why not, e.g. 'uncertainty'
%   Not in the Rust version: uncertainty, correlation matrices, odd window sizes, windows that are larger than in the first pass.
ok = false;
ia = [];
if ~ismember(algorithm, {'fft', 'lsm', 'ensemble', 'ofv'})
    reason = 'no Rust version of this algorithm';
    return
end
if ~piv_rust.available
    reason = 'Rust needs Windows, AVX2';
    return
end
if strcmp(algorithm, 'ofv') % all settings are possible
    ok = true;
    reason = '';
    return
end
sizes = {s.interrogationarea, s.int2, s.int3, s.int4};
reason = 'window sizes';
for p = 1:s.passes
    if ~isscalar(sizes{p}) || ~isfinite(sizes{p}) % e.g. an empty input field
        return
    end
    ia(p) = double(sizes{p}); %#ok<AGROW>
    if p > 1
        ia(p) = round(ia(p) / 2) * 2;
    end
end
if any(mod(ia, 2) ~= 0) || min(ia) < 4 || mod(s.step, 1) ~= 0 || s.step < 1
    return
end
if ~strcmp(algorithm, 'lsm')
    if max(ia) > ia(1) || s.step > ia(1)
        return
    end
    if isfield(s, 'do_pad'), s.do_linear_correlation = s.do_pad; end
    if s.repeat == 1 && s.do_linear_correlation ~= 1
        reason = 'settings';
        return
    end
end
if strcmp(algorithm, 'fft')
    if s.compute_uncertainty == 1
        reason = 'uncertainty';
        return
    elseif s.do_correlation_matrices == 1
        reason = 'correlation matrices';
        return
    elseif s.repeat_last_pass == 1 && s.passes == 1
        reason = 'settings';
        return
    end
end
ok = true;
reason = '';
end
