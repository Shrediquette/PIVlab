% MEX file: same results as piv_FFTmulti? Time of one image pair, error messages
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
cd(root); addpath(root, here);
warning('off', 'all');
A = cell(1, 5); B = cell(1, 5);
for n = 1:5
    A{n} = imread(fullfile(root, 'Example_data', sprintf('Jet_%04dA.jpg', n)));
    B{n} = imread(fullfile(root, 'Example_data', sprintf('Jet_%04dB.jpg', n)));
end
d = {[], []};
for n = 1:5
    [x, y, u, v] = matlab_version(A{n}, B{n}, 0);
    for g = 1:2
        [xr, yr, ur, vr] = piv_rust(A{n}, B{n}, gpu=g-1);
        assert(isequal(x, xr) && isequal(y, yr));
        d{g} = [d{g}; abs(u(:) - ur(:)); abs(v(:) - vr(:))]; %#ok<AGROW>
        assert(nnz(isnan(u) ~= isnan(ur)) < 20)
    end
end
for g = 1:2
    e = sort(d{g}(~isnan(d{g})));
    fprintf('gpu %d: difference median %.1e px, 99 %%: %.1e px, > 0.1 px: %.3f %%\n', g-1, median(e), e(round(0.99*numel(e))), mean(e > 0.1)*100);
end
% many pairs at once = every pair on its own?
stack1 = cat(3, A{:}); stack2 = cat(3, B{:});
[~, ~, u] = piv_rust(stack1, stack2, threads=8);
for n = 1:5
    [~, ~, one] = piv_rust(A{n}, B{n}, threads=1);
    assert(isequaln(one, u(:,:,n)));
end
[~, ~, ug] = piv_rust(stack1, stack2, threads=4, gpu=1);
fprintf('stack: ok. gpu stack - stack: median %.1e\n', median(abs(ug(:) - u(:)), 'omitnan'));
% other image types
[~, ~, u16] = piv_rust(uint16(A{1})*257, uint16(B{1})*257, threads=1);
[~, ~, us] = piv_rust(im2single(A{1}), im2single(B{1}), threads=1);
[~, ~, ud] = piv_rust(im2double(A{1}), im2double(B{1}), threads=1);
fprintf('uint16 / single / double: largest median difference %.1e\n', max([median(abs(u16-u(:,:,1)), 'all', 'omitnan'), median(abs(us-u(:,:,1)), 'all', 'omitnan'), median(abs(ud-u(:,:,1)), 'all', 'omitnan')]));
% wrong inputs: error message, no crash
for k = 1:12
    a = A{1}; b = B{1};
    try
        switch k
            case 1, piv_rust_mex(1);
            case 2, piv_rust(a, b(1:end-1,:));
            case 3, piv_rust(a, b, windows=[64 30]);
            case 4, piv_rust(a(1:50,:), b(1:50,:));
            case 5, piv_rust(int8(a), int8(b));
            case 6, piv_rust(a, b, windows=128, gpu=1);
            case 7, piv_rust([], []);
            case 8, piv_rust(im2single(a), b, prepare=1);
            case 9, piv_rust(a, b, step=0);
            case 10, piv_rust(a, b, threads=0);
            case 11, piv_rust(sparse(double(a)), b);
            case 12, piv_rust(a, b, step=NaN);
        end
        fprintf('NO ERROR in case %d\n', k)
    catch ME
        fprintf('  %s: %s\n', ME.identifier, ME.message)
    end
end
% special cases: black images, one pass, small image
[~, ~, z] = piv_rust(zeros(300, 'uint8'), zeros(300, 'uint8')); assert(all(isnan(z), 'all'))
[~, ~, z] = piv_rust(zeros(300, 'uint8'), zeros(300, 'uint8'), gpu=1); assert(all(isnan(z), 'all'))
rng(1); noise = randi(255, 300, 'uint8'); [~, ~, z] = piv_rust(noise, randi(255, 300, 'uint8')); assert(~isempty(z))
[~, ~, z] = piv_rust(NaN(300), NaN(300)); assert(all(isnan(z), 'all'))
[~, ~, z] = piv_rust(A{1}, B{1}, windows=64); assert(size(z, 1) == 31)
clear mex
[~, ~, z] = piv_rust(A{1}(1:96,1:96), B{1}(1:96,1:96)); assert(~isempty(z))
% time
all_threads = maxNumCompThreads;
for threads = [1 all_threads]
    maxNumCompThreads(threads);
    fprintf('%2d threads: piv_FFTmulti %.1f ms, Rust MEX %.1f ms\n', threads, time_of('matlab', A, B, 0, threads), time_of('rust', A, B, 0, threads));
end
fprintf('graphics card: piv_FFTmulti %.1f ms, Rust MEX %.1f ms\n', time_of('matlab', A, B, 1, all_threads), time_of('rust', A, B, 1, all_threads));

function [x, y, u, v] = matlab_version(a, b, gpu)
[x, y, u, v] = piv.piv_FFTmulti(image1=a, image2=b, interrogationarea=64, step=32, passes=3, int2=32, int3=16, use_gpu=gpu, show_warnings=0);
end

function t = time_of(version, A, B, gpu, threads)
t = zeros(1, 17);
for k = 1:17
    n = mod(k-1, 5) + 1;
    tic
    if strcmp(version, 'matlab')
        [~, ~, u, v] = matlab_version(A{n}, B{n}, gpu); %#ok<ASGLU>
    else
        [~, ~, u, v] = piv_rust(A{n}, B{n}, gpu=gpu, threads=threads); %#ok<ASGLU>
    end
    t(k) = toc;
end
t = median(t(3:end)) * 1000; % the first two are warm up
end
