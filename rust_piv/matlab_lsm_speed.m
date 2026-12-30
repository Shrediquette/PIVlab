% Time of piv.piv_FFTlsm_rust and piv.piv_FFTlsm (64/32/16 and 64/32 px), without reading and pre-processing. Run it alone.
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);
A = imread(fullfile(root, 'Example_data', 'Jet_0001A.jpg')); A = A(:, :, 1);
B = imread(fullfile(root, 'Example_data', 'Jet_0001B.jpg')); B = B(:, :, 1);
big1 = [A fliplr(A); flipud(A) rot90(A, 2)]; % 4 x as large: like a 2560 x 2160 camera
big2 = [B fliplr(B); flipud(B) rot90(B, 2)];
images = {A, B; big1, big2(:, :)};
images{2, 1} = big1(1:min(end, 2160), 1:min(end, 2560)); images{2, 2} = big2(1:min(end, 2160), 1:min(end, 2560));
cores = maxNumCompThreads;
for i = 1:2
    for passes = [2 3]
        s = {'image1', images{i, 1}, 'image2', images{i, 2}, 'interrogationarea', 64, 'step', 32, 'passes', passes, 'int2', 32, 'int3', 16};
        fprintf('%d x %d px, %d passes, ms per pair:', size(images{i, 1}, 2), size(images{i, 1}, 1), passes)
        maxNumCompThreads(1);
        rust = measure(@piv.piv_FFTlsm_rust, s, 5); matlab = measure(@piv.piv_FFTlsm, s, 2);
        fprintf(' one core: MATLAB %.0f, Rust %.0f (%.1fx)', matlab, rust, matlab/rust)
        maxNumCompThreads(cores);
        rust = measure(@piv.piv_FFTlsm_rust, s, 10); matlab = measure(@piv.piv_FFTlsm, s, 3);
        fprintf(' | all %d cores: MATLAB %.0f, Rust %.0f (%.1fx)', cores, matlab, rust, matlab/rust)
        fprintf(' | Rust graphics card %.0f', measure(@piv.piv_FFTlsm_rust, [s {'use_gpu', 1}], 10))
        card = measure(@piv.piv_FFTlsm, [s {'use_gpu', 1}], 5);
        multi = measure(@piv.piv_FFTmulti, s, 3);
        fprintf(' | MATLAB graphics card %.0f | piv_FFTmulti all cores %.0f\n', card, multi)
    end
end

function t = measure(f, s, n)
[~, ~, ~, ~] = f(s{:}); % first call: loading
t = zeros(1, n);
for k = 1:n, tic; [~, ~, ~, ~] = f(s{:}); t(k) = toc * 1000; end
t = median(t);
end
