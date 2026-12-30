% Least squares matching in PIVlab on a series of images: read, pre-process and analyse. Run it alone.
% matlab -batch "cd rust_piv; matlab_lsm_series"
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);
folder = tempname;
mkdir(folder);
jet = strings(1, 10);
for n = 1:5
    jet(2*n - 1) = fullfile(folder, sprintf('jet%dA.bmp', n));
    jet(2*n) = fullfile(folder, sprintf('jet%dB.bmp', n));
    imwrite(imread(fullfile(root, 'Example_data', sprintf('Jet_%04dA.jpg', n))), jet(2*n - 1));
    imwrite(imread(fullfile(root, 'Example_data', sprintf('Jet_%04dB.jpg', n))), jet(2*n));
end
[X, Y] = meshgrid(1:5120, 1:5120);
o = simulate.particle_images(ImageSize=[5120 5120], X=X, Y=Y, U=3.3 + 1.2*sin(2*pi*Y/700), V=-1.7 + 0.8*cos(2*pi*X/500), ...
    Particles=2600000, Diameter=3, DiameterVariation=0.5, SheetThickness=1, PeakIntensity=180, Noise=0.02, Seed=5);
large = [string(fullfile(folder, 'largeA.bmp')), string(fullfile(folder, 'largeB.bmp'))];
imwrite(o.A{1}, large(1));
imwrite(o.B{1}, large(2));
clear X Y o
c = parcluster('Processes');
c.NumWorkers = 24;
pool = parpool(c, 24);
% name, files, pairs, pairs for MATLAB on the processor
series = {'1392 x 1040', jet, 200, 100; '5120 x 5120', large, 24, 24};
for k = 1:2
    measure(series{k,1}, 'Rust card', series{k,2}, series{k,3}, 'lsm', true, true)
    measure(series{k,1}, 'Rust processor', series{k,2}, series{k,3}, 'lsm', false, true)
    measure(series{k,1}, 'MATLAB processor', series{k,2}, series{k,4}, 'lsm', false, false)
end
% every worker uses the graphics card, instead of only one MATLAB with read-ahead
for workers = [4 8 16 24]
    every_worker(series{1,1}, workers, series{1,2}, series{1,3})
end
for workers = [2 3] % 2 GB of graphics memory each
    every_worker(series{2,1}, workers, series{2,2}, series{2,3})
end
% new workers: the old ones still have memory of the graphics card
delete(pool)
pool = parpool(c, 24);
% at the end: MATLAB keeps the memory of the graphics card, that would slow down the Rust version
for k = 1:2
    measure(series{k,1}, 'MATLAB card', series{k,2}, series{k,3}, 'lsm', true, false)
end
delete(pool)
rmdir(folder, 's')

function measure(images, name, files, pairs, algorithm, gpu, rust)
all = repmat(files, 1, ceil(2 * pairs / numel(files)));
imgs = pivlab.readImages(all(1:2*pairs), "pairwise");
options = {'Algorithm', algorithm, 'GPU', gpu, 'Rust', rust, 'Parallel', true, 'Passes', 3, 'InterrogationArea', 64, 'Step', 32, 'PassSizes', [32 16 16], 'Verbose', false};
try
    pivlab.analyze(imgs, options{:}, Pairs=1:min(pairs, 24)); % warm up
    tic
    pivlab.analyze(imgs, options{:});
    t = toc;
    fprintf('%s, %-16s: %d pairs in %.1f s = %.2f pairs/s\n', images, name, pairs, t, pairs / t);
catch err
    fprintf('%s, %-16s: %s\n', images, name, err.message);
end
end

function every_worker(images, workers, files, pairs)
s = struct('autolimit', 1, 'roirect', [], 'clahe', 1, 'clahesize', 64, 'highp', 0, 'highpsize', 15, 'intenscap', 0, 'wienerwurst', 0, 'wienerwurstsize', 3);
common = {'interrogationarea', 64, 'step', 32, 'passes', 3, 'int2', 32, 'int3', 16, 'use_gpu', 1};
n = numel(files) / 2;
A = files(1:2:end);
B = files(2:2:end);
try
    for run = 1:2 % the first one is the warm up
        tic
        parfor (i = 1:pairs, workers)
            k = mod(i - 1, n) + 1;
            a = piv.prepare_image(imread(A(k)), s); %#ok<PFBNS>
            b = piv.prepare_image(imread(B(k)), s); %#ok<PFBNS>
            [~, ~, ~, ~] = piv_rust.piv_FFTlsm('image1', a, 'image2', b, common{:}); %#ok<PFBNS>
        end
        t = toc;
    end
    fprintf('%s, Rust card, used by %d workers: %d pairs in %.1f s = %.2f pairs/s\n', images, workers, pairs, t, pairs / t);
catch err
    fprintf('%s, Rust card, used by %d workers: %s\n', images, workers, err.message);
end
end
