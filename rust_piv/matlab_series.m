% PIVlab itself on a series of images: read, pre-process (PIVlab defaults: auto contrast + CLAHE) and analyse.
% matlab -batch "cd rust_piv; matlab_series"
here = fileparts(mfilename('fullpath'));
addpath(fileparts(here));
data = fullfile(here, 'data');
files = strings(1, 10);
for n = 1:5
    for k = 1:2
        letter = char('A' + k - 1);
        img = imread(fullfile(fileparts(here), 'Example_data', sprintf('Jet_%04d%s.jpg', n, letter)));
        files(2*n - 2 + k) = fullfile(data, sprintf('jet%d%s.bmp', n, letter)); % uncompressed: no difference between JPEG readers
        imwrite(img, files(2*n - 2 + k));
        s = pivlab.defaults();
        write_raw(fullfile(data, sprintf('jet%d%s_prep.bin', n, letter)), piv.prepare_image(img, struct('autolimit', 1, 'roirect', [], 'clahe', 1, ...
            'clahesize', 64, 'highp', 0, 'highpsize', 15, 'intenscap', 0, 'wienerwurst', 0, 'wienerwurstsize', 3)));
    end
end
disp(s.preprocess); disp(s.analysis)
fid = fopen(fullfile(data, 'matlab_series.csv'), 'w');
fprintf(fid, 'device,workers,pairs,seconds\n');
options = {'Rust', false, 'Passes', 3, 'InterrogationArea', 64, 'Step', 32, 'PassSizes', [32 16 16], 'Verbose', false};
maxNumCompThreads(1);
imgs = pivlab.readImages(repmat(files, 1, 4), "pairwise");
pivlab.analyze(imgs, options{:}, Pairs=1:3, Parallel=false, GPU=false); % warm up
tic; r = pivlab.analyze(imgs, options{:}, Parallel=false, GPU=false); t = toc;
report(fid, 'cpu', 1, 20, t)
maxNumCompThreads('automatic');
for n = 1:5, write_raw(fullfile(data, sprintf('ref_series_jet%d.bin', n)), cat(3, r.u(:,:,n), r.v(:,:,n))); end
for workers = [24 32]
    c = parcluster('Processes'); c.NumWorkers = workers;
    pool = parpool(c, workers);
    imgs = pivlab.readImages(repmat(files, 1, 80), "pairwise"); % 400 pairs
    warm = pivlab.readImages(repmat(files, 1, 20), "pairwise");
    pivlab.analyze(warm, options{:}, Parallel=true, GPU=false);
    for k = 1:2
        tic; pivlab.analyze(imgs, options{:}, Parallel=true, GPU=false); report(fid, 'cpu', workers, 400, toc)
    end
    if workers == 24
        pivlab.analyze(warm, options{:}, Parallel=true, GPU=true);
        for k = 1:2
            tic; pivlab.analyze(imgs, options{:}, Parallel=true, GPU=true); report(fid, 'gpu', workers, 400, toc)
        end
    end
    delete(pool)
end
fclose(fid);

function report(fid, device, workers, pairs, t)
fprintf('PIVlab, %s, %d workers: %d pairs in %.2f s = %.1f pairs/s\n', device, workers, pairs, t, pairs / t);
fprintf(fid, '%s,%d,%d,%.3f\n', device, workers, pairs, t);
end

function write_raw(file, x)
f = fopen(file, 'w');
fwrite(f, [size(x, 1) size(x, 2) size(x, 3)], 'int32');
if isa(x, 'uint8'), fwrite(f, x, 'uint8'); else, fwrite(f, single(x), 'single'); end
fclose(f);
end
