function ok = runs_on_gpu(s)
%RUNS_ON_GPU true if the analysis with the settings s (see piv.analyze_pair) will use the graphics card.
%   The algorithm must support it, the user must want it, and the computer must have a suitable card.
ok = false;
if s.use_gpu == 1 && ismember(s.algorithm, {'fft', 'lsm', 'ensemble', 'ofv'})
    if piv.uses_rust(s)
        ok = piv_rust.gpu_available && piv_rust.gpu_windows(s);
    else
        ok = piv.gpu_available;
    end
end
end
