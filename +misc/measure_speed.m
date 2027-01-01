function speed = measure_speed(src, s, workers, seconds, update)
%MEASURE_SPEED Image pairs per second with a number of parallel workers, for misc.speed_test.
%   speed = misc.measure_speed(src, s, workers, seconds, update)
%   src       see misc.speed_images
%   s         see misc.speed_settings
%   workers   0: without parallel processing. Otherwise a parallel pool with at least so many workers must be open: the
%             other workers have nothing to do
%   seconds   duration. Every worker analyses at least one image pair
%   update    optional: function that is called again and again, e.g. for a progress bar. It returns true to cancel
%             (speed = NaN)
% All workers analyse during the whole measurement: the start of an analysis is not included, and the speed does not depend on
% the number of image pairs.
speed = NaN;
if nargin < 5
    update = @never_cancel;
end
if workers == 0
    [pairs, time] = misc.speed_worker(src, s, seconds);
    speed = pairs / time;
    return
end
pool = gcp('nocreate');
if piv.runs_on_gpu(s) % as in piv.analyze_pairs
    if piv.uses_rust(s)
        workers_on_card = piv_rust.gpu_workers(s, src.image_size, workers);
    else
        workers_on_card = 0;
    end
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
    jobs(i) = parfeval(pool, @misc.speed_worker, 2, src, s, seconds); %#ok<AGROW>
end
while ~all(strcmp({jobs.State}, 'finished'))
    if update()
        cancel(jobs)
        release_card(pool, s)
        return
    end
    pause(0.1)
end
release_card(pool, s)
[pairs, time] = fetchOutputs(jobs);
speed = sum(pairs ./ time);
end

function release_card(pool, s)
% the next measurement needs the memory of the graphics card, too (see piv_rust.gpu_workers)
if s.use_gpu == 1
    wait(parfevalOnAll(pool, @piv_rust.release_gpu, 0))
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
