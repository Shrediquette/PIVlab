% Compare piv_rust.piv_FFTmulti (processor, graphics card) with piv.piv_FFTmulti: Jet example images and simulated images, many settings.
% Reference: piv.piv_FFTmulti on the graphics card. CASES (optional): numbers of the settings, IMAGES: numbers of the images
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(root);
assert(piv_rust.available, 'piv_rust.rust_mex does not run here')
folder = fullfile(root, 'Example_data');
images = {};
for i = 1:2
    images(end+1, :) = {sprintf('jet%d', i), imread(fullfile(folder, sprintf('Jet_%04dA.jpg', i))), imread(fullfile(folder, sprintf('Jet_%04dB.jpg', i)))}; %#ok<SAGROW>
end
[X, Y] = meshgrid(1:420, 1:330);
s = simulate.particle_images(ImageSize=[330 420], X=X, Y=Y, U=3.3 + 1.2*sin(2*pi*Y/128), V=-1.7 + 0.8*cos(2*pi*X/90), Particles=14000, ...
    Diameter=3, DiameterVariation=0.5, SheetThickness=1, PeakIntensity=180, Noise=0.02, Seed=5);
images(end+1, :) = {'simulated', s.A{1}, s.B{1}};
part = s.A{1}; part2 = s.B{1}; part(:, 201:end) = 16; part2(:, 201:end) = 16;
images(end+1, :) = {'half grey', part, part2};
images(end+1, :) = {'odd size', s.A{1}(1:301, 1:387), s.B{1}(1:301, 1:387)};
rng(1); images(end+1, :) = {'only noise', uint8(60*rand(300)), uint8(60*rand(300))};
three = {'passes', 3, 'int2', 32, 'int3', 16};
high = {'imdeform', '*spline', 'do_linear_correlation', 1};
cases = {
    '64/32',            {'passes', 2, 'int2', 32}
    '64/32/16',         three
    '64',               {'passes', 1}
    '32, linear corr.', {'passes', 1, 'interrogationarea', 32, 'step', 16, 'do_linear_correlation', 1}
    '64/48/24/12',      {'passes', 4, 'int2', 48, 'int3', 24, 'int4', 12}
    '48/20 step 13',    {'passes', 2, 'interrogationarea', 48, 'step', 13, 'int2', 20}
    'no autocorr.',     [three {'mask_auto', 1}]
    '64 no autocorr.',  {'passes', 1, 'mask_auto', 1}
    'high',             [three high]
    'extreme',          [three high {'repeat', 1}]
    'extreme 64/32',    [{'passes', 2, 'int2', 32} high {'repeat', 1}]
    'high, no autoc.',  [three high {'mask_auto', 1}]
    '64 extreme',       [{'passes', 1, 'mask_auto', 1} high {'repeat', 1}]
    '2D Gauss',         [three {'subpixfinder', 2}]
    'repeat last',      [three {'repeat_last_pass', 1}]
    'repeat high 2D',   [three high {'repeat_last_pass', 1, 'delta_diff_min', 0.001, 'subpixfinder', 2}]
    'mask + ROI',       [three {'mask_inpt', 1, 'roi_inpt', [21 11 250 220]}]
    'extreme mask ROI', [three high {'repeat', 1, 'mask_inpt', 1, 'roi_inpt', [21 11 250 220]}]
    '128/64',           {'passes', 2, 'interrogationarea', 128, 'step', 64, 'int2', 64}
    '128 no autocorr.', {'passes', 1, 'interrogationarea', 128, 'step', 64, 'mask_auto', 1}
    '200/100/48 high',  [{'passes', 3, 'interrogationarea', 200, 'step', 100, 'int2', 100, 'int3', 48} high]
    '192/96 extreme',   [{'passes', 2, 'interrogationarea', 192, 'step', 64, 'int2', 96, 'subpixfinder', 2} high {'repeat', 1}]
    'last pass linear', [three {'imdeform_last_pass', '*linear', 'limit_peak_search_area', 0}]
    };
if ~exist('CASES', 'var'), CASES = 1:size(cases, 1); end
if ~exist('IMAGES', 'var'), IMAGES = 1:size(images, 1); end
fprintf('%-10s %-17s %-12s %7s | u,v: median     99 %%      max   >0.01px   >0.1px | NaN diff. | corr max   u2,v2 >0.01px   NaN diff.\n', 'image', 'settings', '', 'vectors')
for i = IMAGES
    A = images{i, 2}(:, :, 1);
    B = images{i, 3}(:, :, 1);
    masked = false(size(A));
    masked(100:180, 120:220) = true;
    for k = CASES
        set = [{'image1', A, 'image2', B, 'interrogationarea', 64, 'step', 32} cases{k, 2}];
        c = struct;
        for n = 1:2:numel(set), c.(set{n}) = set{n+1}; end % later settings replace earlier ones
        if isfield(c, 'mask_inpt'), c.mask_inpt = masked; end
        set = namedargs2cell(c);
        m = cell(1, 11);
        [text, m{:}] = evalc('piv.piv_FFTmulti(set{:})');
        for version = {'Rust', 'Rust card', 'MATLAB card'}
            r = cell(1, 11);
            use_gpu = ~strcmp(version{1}, 'Rust');
            if strcmp(version{1}, 'MATLAB card')
                if ~piv.gpu_available, continue, end
                [text2, r{:}] = evalc('piv.piv_FFTmulti(set{:}, ''use_gpu'', 1)');
            else
                [text2, r{:}] = evalc('piv_rust.piv_FFTmulti(set{:}, ''use_gpu'', double(use_gpu))');
            end
            d = abs(double([m{3}(:) - r{3}(:); m{4}(:) - r{4}(:)]));
            known = sort(d(~isnan(d)));
            q = [NaN NaN NaN];
            if ~isempty(known), q = [median(known) known(ceil(0.99*numel(known))) known(end)]; end
            note = '';
            for n = [1 2 5]
                if ~isequal(m{n}, r{n}), note = [note sprintf(' OUTPUT %d DIFFERENT', n)]; end %#ok<AGROW>
            end
            for n = [1:6 9 10]
                if ~strcmp(class(m{n}), class(r{n})), note = [note sprintf(' CLASS %d', n)]; end %#ok<AGROW>
            end
            if isempty(text) ~= isempty(text2), note = [note ' TEXT']; end %#ok<AGROW>
            d2 = abs([m{9}(:) - r{9}(:); m{10}(:) - r{10}(:)]);
            fprintf('%-10s %-17s %-12s %7d | %11.1e %8.1e %8.1e %8.3f%% %7.3f%% | %6d    | %8.1e %12.3f%% %9d%s\n', images{i, 1}, cases{k, 1}, version{1}, numel(m{3}), q, ...
                100*mean(known > 0.01), 100*mean(known > 0.1), nnz(isnan(m{3}) ~= isnan(r{3})), max(abs(m{6}(:) - r{6}(:))), 100*mean(d2(:) > 0.01), nnz(isnan(m{9}) ~= isnan(r{9})), note)
        end
    end
end
