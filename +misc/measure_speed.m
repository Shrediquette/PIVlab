function speed = measure_speed(src, s, workers, seconds, min_pairs, update)
%MEASURE_SPEED Image pairs per second with a number of parallel workers, for misc.speed_test.
%   speed = misc.measure_speed(src, s, workers, seconds, min_pairs, update)
%   src       see misc.speed_images
%   s         see misc.speed_settings
%   workers   0: without parallel processing. Otherwise a parallel pool with at least so many workers must be open: the
%             other workers have nothing to do
%   seconds   duration
%   min_pairs every worker analyses at least so many image pairs, also if it takes longer
%   update    optional: function that is called again and again, e.g. for a progress bar. It returns true to cancel
%             (speed = NaN)
% All workers analyse during the whole measurement: the start of an analysis is not included, and the speed does not depend on
% the number of image pairs. Without parallel processing, the other work of the PIVlab window is included (see misc.speed_worker).
speed = NaN;
if nargin < 6
    update = @never_cancel;
end
if workers == 0
    [pairs, time] = misc.speed_worker(src, s, seconds, min_pairs, update);
    if ~update()
        speed = pairs / time;
    end
    return
end
pool = gcp('nocreate');
if piv.runs_on_gpu(s) % as in piv.analyze_pairs
    workers_on_card = piv_rust.gpu_workers(s, src.image_size, workers);
    if workers_on_card == 0 % the workers only prepare the images
        time = this_matlab(src, s, workers, 4);
        if ~update()
            pairs = min(60, max(4, round(4 / time * seconds)));
            speed = pairs / this_matlab(src, s, workers, pairs);
        end
        return
    end
    workers = workers_on_card;
end
for i = 1:workers
    jobs(i) = parfeval(pool, @misc.speed_worker, 2, src, s, seconds, min_pairs); %#ok<AGROW>
end
while ~all(strcmp({jobs.State}, 'finished'))
    if update()
        cancel(jobs)
        release_card(s)
        return
    end
    pause(0.1)
end
release_card(s)
[pairs, time] = fetchOutputs(jobs);
speed = sum(pairs ./ time);
end

function release_card(s)
% the next measurement needs the memory of the graphics card, too (see piv_rust.gpu_workers)
if s.use_gpu == 1
    wait(piv_rust.release_workers)
end
end

function time = this_matlab(src, s, workers, pairs)
start = tic;
piv.analyze_pairs(src, mod(0:pairs - 1, 4) + 1, src.cam, src.background, cell(1, pairs), s, [], workers);
time = toc(start);
end

function stop = never_cancel
stop = false;
end
