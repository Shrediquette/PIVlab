function [ok, reason] = uses_rust(s)
%USES_RUST true if an analysis with the settings s (see piv.analyze_pair) is calculated by the Rust version (+piv_rust).
%   [ok, reason] = piv.uses_rust(s)
%   reason   if not: why
%   The Rust version gives practically the same vectors as the MATLAB version, but is much faster. It is always
%   used when it runs on this computer and has all the options of the analysis, unless s.use_rust is 0.
[ok, ~, reason] = piv_rust.possible(s.algorithm, s);
if ok && s.use_rust ~= 1
    ok = false;
    reason = 'switched off';
end
end
