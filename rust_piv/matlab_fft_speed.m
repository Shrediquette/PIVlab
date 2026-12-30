% Time of piv_rust.piv_FFTmulti and piv.piv_FFTmulti without reading and pre-processing, and the difference of the vectors
% (simulated particles, known displacement; 1392 x 1040, 2560 x 2160 and 5120 x 5120 px). Run it alone.
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);
sizes = [1040 1392; 2160 2560; 5120 5120];
results = cell(size(sizes, 1), 2);
images = cell(size(sizes, 1), 2);
for i = 1:size(sizes, 1)
    [X, Y] = meshgrid(1:sizes(i, 2), 1:sizes(i, 1));
    U = 3.3 + 1.2 * sin(2*pi*Y / 700);
    V = -1.7 + 0.8 * cos(2*pi*X / 500);
    o = simulate.particle_images(ImageSize=sizes(i, :), X=X, Y=Y, U=U, V=V, Particles=round(numel(X)/10), Diameter=3, ...
        DiameterVariation=0.5, SheetThickness=1, PeakIntensity=180, Noise=0.02, Seed=5);
    images(i, :) = [o.A(1) o.B(1)];
end
clear X Y U V o
names = {'MATLAB', 'Rust', 'Rust graphics card', 'MATLAB graphics card'}; % MATLAB keeps the memory of the graphics card: last
for method = 1:4
    for i = 1:size(sizes, 1)
        for passes = [2 3]
            s = {'image1', images{i, 1}, 'image2', images{i, 2}, 'interrogationarea', 64, 'step', 32, 'passes', passes, ...
                'int2', 32, 'int3', 16, 'use_gpu', double(method > 2)};
            runs = 8;
            if method == 1, runs = 2; end
            t = zeros(1, runs);
            for k = 1:runs + 1 % the first one does not count
                tic
                if method == 2 || method == 3
                    [~, ~, u, v] = piv_rust.piv_FFTmulti(s{:});
                else
                    [~, ~, u, v] = piv.piv_FFTmulti(s{:});
                end
                t(max(k - 1, 1)) = toc;
            end
            if method == 1
                results{i, passes - 1} = {u, v};
            end
            m = results{i, passes - 1};
            d = max(abs(u(:) - m{1}(:)), abs(v(:) - m{2}(:)));
            fprintf('%-20s %d x %d, %d passes: %6.0f ms, difference to MATLAB median %.1e, max %.1e px, > 0.01 px: %.4f %%, NaN %d\n', ...
                names{method}, sizes(i, 2), sizes(i, 1), passes, 1000 * median(t), median(d, 'omitnan'), max(d), ...
                100 * mean(d > 0.01), nnz(isnan(u) ~= isnan(m{1})))
        end
    end
end
