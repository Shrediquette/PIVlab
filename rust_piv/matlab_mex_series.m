% Series of images inside MATLAB: PIVlab with the Rust MEX file instead of piv_FFTmulti (needs the BMP files of matlab_series.m)
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
cd(root); addpath(root, here);
files = strings(1, 10);
for n = 1:5
    files(2*n-1) = fullfile(here, 'data', sprintf('jet%dA.bmp', n));
    files(2*n) = fullfile(here, 'data', sprintf('jet%dB.bmp', n));
end
n = 400;
imgs = pivlab.readImages(repmat(files, 1, n/5), "pairwise");
src = struct('filepath', {imgs.filepath}, 'framenum', imgs.framenum, 'framepart', imgs.framepart);
s = struct('autolimit', 1, 'roirect', [], 'clahe', 1, 'clahesize', 64, 'highp', 0, 'highpsize', 15, 'intenscap', 0, ...
    'wienerwurst', 0, 'wienerwurstsize', 3, 'windows', [64 32 16]);
common_data = struct('src', src, 'cam', imgs.cam, 'bg', imgs.background, 's', s);

% one core: how long do reading + pre-processing take, how long the analysis?
maxNumCompThreads(1);
t_prepare = 0; t_piv = 0;
only_one = struct('Value', common_data);
for i = 1:25
    tic; [image1, image2] = piv.prepare_pair(only_one, i); a = toc;
    tic; [~, ~, u, v] = piv_rust(image1, image2, threads=1); b = toc;
    if i > 5, t_prepare = t_prepare + a/20; t_piv = t_piv + b/20; end
end
maxNumCompThreads('automatic');
fprintf('1 core: MATLAB reading + pre-processing %.0f ms, Rust MEX %.0f ms = %.1f pairs/s\n', t_prepare*1000, t_piv*1000, 1/(t_prepare+t_piv));

% without parallel pool: MATLAB reads the images, the MEX file does everything else with several pairs at once
for gpu = 0:1
    threads = 32; if gpu == 1, threads = 8; end
    for k = 1:3 % 1: warm up
        tic
        U = cell(1, n/40);
        for part = 1:n/40
            image1 = zeros(1040, 1392, 40, 'uint8'); image2 = image1;
            for j = 1:40
                image1(:,:,j) = imread(files(2*mod(j-1, 5)+1));
                image2(:,:,j) = imread(files(2*mod(j-1, 5)+2));
            end
            [~, ~, U{part}] = piv_rust(image1, image2, gpu=gpu, threads=threads, prepare=1);
        end
        t = toc;
        if k > 1, fprintf('no pool, MEX with %d threads, gpu %d: %.1f pairs/s\n', threads, gpu, n/t); end
    end
end

for workers = [8 24]
    c = parcluster('Processes'); c.NumWorkers = workers;
    pool = parpool(c, workers);
    common = parallel.pool.Constant(common_data);
    for gpu = 0:1
        for k = 1:3 % 1: warm up
            R = cell(1, n);
            tic
            parfor i = 1:n
                R{i} = mex_pair(common, i, s, gpu);
            end
            t = toc;
            if k > 1, fprintf('pool, %d workers, MEX in every worker, gpu %d: %.1f pairs/s\n', workers, gpu, n/t); end
        end
    end
    % as piv.analyze_pairs_gpu: the workers prepare the images, this MATLAB uses the graphics card
    ahead = 8;
    for k = 1:3
        tic
        jobs = cell(1, ahead);
        for i = 1:ahead, jobs{i} = parfeval(pool, @piv.prepare_pair, 2, common, i); end
        for i = 1:n
            j = mod(i-1, ahead) + 1;
            [image1, image2] = fetchOutputs(jobs{j});
            if i + ahead <= n, jobs{j} = parfeval(pool, @piv.prepare_pair, 2, common, i + ahead); end
            [x, y, u, v] = piv_rust(image1, image2, gpu=1);
        end
        t = toc;
        if k > 1, fprintf('pool, %d workers prepare, MEX on the graphics card in one MATLAB: %.1f pairs/s\n', workers, n/t); end
    end
    if workers == 24
        options = {'Passes', 3, 'InterrogationArea', 64, 'Step', 32, 'PassSizes', [32 16 16], 'Verbose', false};
        pivlab.analyze(imgs, options{:}, Pairs=1:72, Parallel=true, GPU=false); % warm up
        tic; r = pivlab.analyze(imgs, options{:}, Pairs=1:150, Parallel=true, GPU=false); fprintf('PIVlab, %d workers: %.1f pairs/s\n', workers, 150/toc);
        d = []; % same results?
        for i = 1:5, d = [d; reshape(abs(R{i}.u - r.u(:,:,i)), [], 1)]; end %#ok<AGROW>
        d = sort(d(~isnan(d)));
        fprintf('u, MEX - PIVlab: median %.1e, 99 %%: %.1e px\n', median(d), d(round(0.99*numel(d))));
        tic; pivlab.analyze(imgs, options{:}, Pairs=1:150, Parallel=true, GPU=true); fprintf('PIVlab, graphics card: %.1f pairs/s\n', 150/toc);
    end
    delete(pool)
end
