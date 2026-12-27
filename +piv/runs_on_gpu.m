function ok = runs_on_gpu(s)
%RUNS_ON_GPU true if the analysis with the settings s (see piv.analyze_pair) will use the graphics card.
%   The algorithm must support it, the user must want it, and the computer must have a suitable card.
ok = ismember(s.algorithm, {'fft','lsm'}) && s.use_gpu == 1 && piv.gpu_available;
end
