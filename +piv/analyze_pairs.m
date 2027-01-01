function R = analyze_pairs(src, pairs, cam, bg, masks, s, hbar, max_workers)
%ANALYZE_PAIRS Analyze image pairs with the parallel pool, on the processor or on the graphics card.
%   R = piv.analyze_pairs(src, pairs, cam, bg, masks, s, hbar, max_workers)
%
%   src, cam, bg  see import.read_frame
%   pairs         numbers of the image pairs
%   masks         cell, the mask of every pair in pairs (see piv.analyze_pair)
%   s             settings struct of piv.analyze_pair
%   hbar          gui.pivprogress of the PIVlab window, or [] (command line). With the window, the
%                 Cancel button stops the analysis: the remaining cells of R are empty.
%   max_workers   optional: use only so many workers of the pool (speed test)
%   R             cell with the results of piv.analyze_pair
%
%   Needs an open parallel pool. Normally, every worker analyses whole image pairs. Exception: several workers would need too
%   much memory of the graphics card (MATLAB version, or large images, see piv_rust.gpu_workers). Then the workers only
%   prepare the images, and this MATLAB does the PIV.
pool = gcp('nocreate');
pool_size = pool.NumWorkers;
if nargin > 7
    pool_size = min(pool_size, max_workers);
end
on_card = piv.runs_on_gpu(s);
workers = pool_size;
if on_card
    workers = 0;
    if piv.uses_rust(s)
        image1 = import.read_frame(src, 2*pairs(1)-1, cam, bg);
        workers = piv_rust.gpu_workers(s, size(image1, [1 2]), pool_size);
    end
end
if workers > 0
    R = all_on_the_workers(src, pairs, cam, bg, masks, s, hbar, workers);
    if on_card
        wait(parfevalOnAll(@piv_rust.release_gpu, 0)) % other algorithms need the memory, too
    end
else
    R = images_from_the_workers(src, pairs, cam, bg, masks, s, hbar, pool_size);
    piv_rust.release_gpu % other algorithms need the memory, too
end
end

function R = images_from_the_workers(src, pairs, cam, bg, masks, s, hbar, pool_size)
% the workers read and prepare the images, this MATLAB calculates on the graphics card
n = numel(pairs);
R = cell(1, n);
pool = gcp('nocreate');
common = parallel.pool.Constant(struct('src', src, 'cam', cam, 'bg', bg, 's', s)); % sent to every worker only once
ahead = min([pool_size, 8, n]); % so many pairs are prepared in advance
jobs = cell(1, ahead);                % used again and again, so that old images do not stay in the memory
for i = 1:ahead
    jobs{i} = parfeval(pool, @piv.prepare_pair, 2, common, pairs(i));
end
try
    for i = 1:n
        if ~isempty(hbar)
            drawnow % Cancel button
            if exist(fullfile(userpath, 'cancel_piv'), 'file')
                break
            end
        end
        k = mod(i - 1, ahead) + 1;
        [image1, image2] = fetchOutputs(jobs{k});
        if i + ahead <= n
            jobs{k} = parfeval(pool, @piv.prepare_pair, 2, common, pairs(i + ahead));
        end
        R{i} = piv.analyze_prepared_pair(image1, image2, masks{i}, s);
        if ~isempty(hbar)
            hbar.iterate(1);
        end
    end
catch ME
    stop_jobs(jobs)
    rethrow(ME)
end
stop_jobs(jobs)
end

function R = all_on_the_workers(src, pairs, cam, bg, masks, s, hbar, workers)
% the workers read, prepare and calculate
R = cell(1, numel(pairs));
window = ~isempty(hbar);
parfor (i = 1:numel(pairs), workers)
    if window && exist(fullfile(userpath, 'cancel_piv'), 'file')
        continue
    end
    image1 = import.read_frame(src, 2*pairs(i)-1, cam, bg);
    image2 = import.read_frame(src, 2*pairs(i), cam, bg);
    R{i} = piv.analyze_pair(image1, image2, masks{i}, s);
    if window
        hbar.iterate(1); %#ok<PFBNS>
    end
end
end

function stop_jobs(jobs)
for i = 1:numel(jobs)
    cancel(jobs{i}); % no effect on finished jobs
end
end
