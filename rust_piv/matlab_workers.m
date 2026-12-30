% PIVlab with fewer parallel workers (needs the BMP files of matlab_series.m)
here = fileparts(mfilename('fullpath'));
addpath(fileparts(here));
files = strings(1, 10);
for n = 1:5
    files(2*n-1) = fullfile(here, 'data', sprintf('jet%dA.bmp', n));
    files(2*n) = fullfile(here, 'data', sprintf('jet%dB.bmp', n));
end
options = {'Rust', false, 'Passes', 3, 'InterrogationArea', 64, 'Step', 32, 'PassSizes', [32 16 16], 'Verbose', false};
imgs = pivlab.readImages(repmat(files, 1, 32), "pairwise"); % 160 pairs
for workers = [8 16]
    c = parcluster('Processes'); c.NumWorkers = workers;
    pool = parpool(c, workers);
    pivlab.analyze(imgs, options{:}, Pairs=1:3*workers, Parallel=true, GPU=false); % warm up
    tic; pivlab.analyze(imgs, options{:}, Parallel=true, GPU=false); t = toc;
    fprintf('PIVlab, cpu, %d workers: %.1f pairs/s\n', workers, 160 / t);
    delete(pool)
end
