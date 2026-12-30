function ok = rust_available
%RUST_AVAILABLE true if the Rust version of the least squares matching (piv.lsm_mex) runs on this computer.
%   There must be a MEX file for this operating system, and the processor must have AVX2 (Intel since 2013, AMD since 2015).
%   The MEX file tests the processor itself, before it calculates anything.
persistent available % the answer does not change
if isempty(available)
    available = false;
    try
        available = piv.lsm_mex() == 1;
    catch % no MEX file for this computer, or it cannot be loaded
    end
end
ok = available;
end
