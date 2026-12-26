function R = analyze_pairs_gpu(src, pairs, cam, bg, masks, s, hbar)
%ANALYZE_PAIRS_GPU Analyze image pairs: the parallel workers prepare the images, the graphics card does the PIV.
%   R = piv.analyze_pairs_gpu(src, pairs, cam, bg, masks, s, hbar)
%
%   src, cam, bg  see import.read_frame
%   pairs         numbers of the image pairs
%   masks         cell, the mask of every pair in pairs (see piv.analyze_pair)
%   s             settings struct of piv.analyze_pair, with s.algorithm = 'fft' or 'lsm' and s.use_gpu = 1
%   hbar          gui.pivprogress of the PIVlab window, or [] (command line). With the window, the
%                 Cancel button stops the analysis: the remaining cells of R are empty.
%   R             cell with the results of piv.analyze_pair
%
%   Needs an open parallel pool. Only this MATLAB uses the graphics card: several workers would share its memory.
n = numel(pairs);
R = cell(1, n);
pool = gcp('nocreate');
common = parallel.pool.Constant(struct('src', src, 'cam', cam, 'bg', bg, 's', s)); % sent to every worker only once
ahead = min([pool.NumWorkers, 8, n]); % so many pairs are prepared in advance
jobs = cell(1, ahead);                % used again and again, so that old images do not stay in the memory
for i = 1:ahead
    jobs{i} = parfeval(pool, @piv.prepare_pair, 2, common, pairs(i));
end
s.images_prepared = 1;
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
        R{i} = piv.analyze_pair(image1, image2, masks{i}, s);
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

function stop_jobs(jobs)
for i = 1:numel(jobs)
    cancel(jobs{i}); % no effect on finished jobs
end
end
