% MATLAB reference for the Rust version of piv_FFTmulti: results and timings on the Jet images.
% Run in a fresh MATLAB:  matlab -batch "matlab_reference"
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
cd(root); addpath(root);
data = fullfile(here, 'data');
warning('off', 'all');
last_pass = {'*linear', '*spline'}; % linear everywhere / PIVlab default (spline in the last pass)
names = {'linear', 'spline'};
runs = 15;
A = cell(1, 5); B = cell(1, 5);
for n = 1:5
    A{n} = imread(fullfile(root, 'Example_data', sprintf('Jet_%04dA.jpg', n)));
    B{n} = imread(fullfile(root, 'Example_data', sprintf('Jet_%04dB.jpg', n)));
    write_raw(fullfile(data, sprintf('jet%dA.bin', n)), A{n});
    write_raw(fullfile(data, sprintf('jet%dB.bin', n)), B{n});
end
write_raw(fullfile(data, 'disk5.bin'), single(fspecial('disk', 5) / max(fspecial('disk', 5), [], 'all')));
write_raw(fullfile(data, 'disk10.bin'), single(fspecial('disk', 10) / max(fspecial('disk', 10), [], 'all')));
fid = fopen(fullfile(data, 'matlab_times.csv'), 'w');
fprintf(fid, 'device,threads,mode,passes,median_ms,min_ms\n');
all_threads = maxNumCompThreads;
for passes = [1 2 3]
    for m = 1:2
        for n = 1:5
            [x, y, u, v, ~, c, ~, ~, u2, v2] = analyse(A{n}, B{n}, passes, last_pass{m}, 0);
            if passes == 1 && m == 2, continue, end
            write_raw(fullfile(data, sprintf('ref_%s_p%d_jet%d.bin', names{m}, passes, n)), cat(3, x, y, u, v, c, u2, v2));
        end
    end
end
for threads = [1 all_threads]
    maxNumCompThreads(threads);
    for m = 1:2
        analyse(A{1}, B{1}, 3, last_pass{m}, 0);
        t = zeros(1, runs);
        for k = 1:runs
            n = mod(k-1, 5) + 1;
            tic; analyse(A{n}, B{n}, 3, last_pass{m}, 0); t(k) = toc;
        end
        fprintf('MATLAB, %d threads, %s: median %.1f ms, fastest %.1f ms\n', threads, names{m}, median(t)*1000, min(t)*1000);
        fprintf(fid, 'cpu,%d,%s,3,%.2f,%.2f\n', threads, names{m}, median(t)*1000, min(t)*1000);
    end
end
if piv.gpu_available
    for m = 1:2
        for k = 1:3, analyse(A{1}, B{1}, 3, last_pass{m}, 1); end % warm up
        t = zeros(1, runs);
        for k = 1:runs
            n = mod(k-1, 5) + 1;
            tic; [~, ~, u, v] = analyse(A{n}, B{n}, 3, last_pass{m}, 1); t(k) = toc;
            if k <= 5, write_raw(fullfile(data, sprintf('gpu_%s_p3_jet%d.bin', names{m}, n)), cat(3, u, v)); end
        end
        fprintf('MATLAB, graphics card, %s: median %.1f ms, fastest %.1f ms\n', names{m}, median(t)*1000, min(t)*1000);
        fprintf(fid, 'gpu,%d,%s,3,%.2f,%.2f\n', all_threads, names{m}, median(t)*1000, min(t)*1000);
    end
end
fclose(fid);

function varargout = analyse(a, b, passes, last_pass, gpu)
varargout = cell(1, 10);
[varargout{:}] = piv.piv_FFTmulti(image1=a, image2=b, interrogationarea=64, step=32, passes=passes, int2=32, int3=16, ...
    imdeform='*linear', imdeform_last_pass=last_pass, use_gpu=gpu, show_warnings=0);
end

function write_raw(file, x)
% rows, columns, layers (int32), then the values column by column (uint8 images: 1 byte, others: single)
f = fopen(file, 'w');
fwrite(f, [size(x, 1) size(x, 2) size(x, 3)], 'int32');
if isa(x, 'uint8'), fwrite(f, x, 'uint8'); else, fwrite(f, single(x), 'single'); end
fclose(f);
end
