function inputs = ensemble_inputs(s)
%ENSEMBLE_INPUTS Settings struct of piv.analyze_pair -> name-value inputs of piv.piv_FFTensemble.
%   inputs = piv.ensemble_inputs(s), then piv.piv_FFTensemble(inputs{:}, 'filepath', ...)
%   Used by the PIVlab window (piv.ensemble_piv_analyze_all) and the command line (pivlab.analyze).
names = {'autolimit','minintens','maxintens','clahe','clahesize','highp','highpsize','intenscap','wienerwurst','wienerwurstsize', ...
    'interrogationarea','step','subpixfinder','passes','int2','int3','int4','mask_auto','imdeform','repeat','do_pad','use_gpu'};
values = cellfun(@(name) s.(name), names, 'UniformOutput', false);
inputs = [names; values];
inputs = [inputs(:)', {'roi_inpt', s.roirect, 'use_rust', piv.uses_rust(s)}];
end
