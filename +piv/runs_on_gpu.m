function ok = runs_on_gpu(s)
%RUNS_ON_GPU true if the analysis with the settings s (see piv.analyze_pair) will use the graphics card.
%   The algorithm must support it, the user must want it, and the computer must have a suitable card.
ok = false;
if s.use_gpu == 1
    switch s.algorithm
        case {'fft', 'lsm'}
            ok = piv.gpu_available;
        case 'lsm_rust'
            ok = piv.rust_gpu_available;
        case 'fft_rust'
            if piv.rust_fft_possible(s)
                ok = piv.rust_gpu_available;
            else % calculated by the MATLAB version
                ok = piv.gpu_available;
            end
    end
end
end
