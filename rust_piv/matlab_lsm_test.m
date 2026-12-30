% Compare piv_rust.piv_FFTlsm with piv.piv_FFTlsm: Jet example images and simulated images, many settings
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(root);
assert(piv_rust.available, 'piv_rust.rust_mex does not run here')
folder = fullfile(root, 'Example_data');
images = {};
for i = 1:3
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
cases = {
    '64/32',        {'passes', 2, 'int2', 32}
    '64/32/16',     {'passes', 3, 'int2', 32, 'int3', 16}
    '64',           {'passes', 1}
    '64/48/24/12',  {'passes', 4, 'int2', 48, 'int3', 24, 'int4', 12}
    '48/20 step 13', {'passes', 2, 'interrogationarea', 48, 'step', 13, 'int2', 20}
    'no autocorr.', {'passes', 2, 'int2', 32, 'mask_auto', 1}
    'mask + ROI',   {'passes', 3, 'int2', 32, 'int3', 16, 'mask_inpt', 1, 'roi_inpt', [21 11 250 220]}
    '128/64',       {'passes', 2, 'interrogationarea', 128, 'step', 64, 'int2', 64}
    };
names = {'x', 'y', 'u', 'v', 'typevector', 'corr', 'u2', 'v2', 'error', 'window'};
fprintf('%-10s %-14s %7s | u,v: median     99 %%      max   >0.01px   >0.1px | NaN diff. | corr max  window diff.  u2 >0.01px\n', 'image', 'settings', 'vectors')
for i = 1:size(images, 1)
    A = images{i, 2}(:, :, 1);
    B = images{i, 3}(:, :, 1);
    masked = false(size(A));
    masked(100:180, 120:220) = true;
    for k = 1:size(cases, 1)
        set = [{'image1', A, 'image2', B, 'interrogationarea', 64, 'step', 32} cases{k, 2}];
        for n = 1:2:numel(set)
            if strcmp(set{n}, 'mask_inpt'), set{n+1} = masked; end
        end
        set = struct2cell_pairs(set);
        m = cell(1, 10); r = m;
        [text, m{:}] = evalc('piv.piv_FFTlsm(set{:})');
        [text2, r{:}] = evalc('piv_rust.piv_FFTlsm(set{:})');
        d = abs(double([m{3}(:) - r{3}(:); m{4}(:) - r{4}(:)]));
        known = sort(d(~isnan(d)));
        q = [NaN NaN NaN];
        if ~isempty(known), q = [median(known) known(ceil(0.99*numel(known))) known(end)]; end
        lost = nnz(isnan(m{3}) ~= isnan(r{3}));
        same = isequal(m{1}, r{1}) && isequal(m{2}, r{2}) && isequal(m{5}, r{5}) && strcmp(text, text2);
        for n = 1:10
            if ~strcmp(class(m{n}), class(r{n})), fprintf('class of %s: %s, %s\n', names{n}, class(m{n}), class(r{n})), end
        end
        note = '';
        if ~same, note = '  x, y, typevector OR TEXT DIFFERENT'; end
        d2 = abs(m{7} - r{7});
        fprintf('%-10s %-14s %7d | %11.1e %8.1e %8.1e %8.3f%% %7.3f%% | %6d    | %8.1e %6d %12.3f%%%s\n', images{i, 1}, cases{k, 1}, numel(m{3}), q, ...
            100*mean(known > 0.01), 100*mean(known > 0.1), lost, max(abs(m{6}(:) - r{6}(:))), nnz(m{10} ~= r{10}), 100*mean(d2(:) > 0.01), note)
    end
end

function out = struct2cell_pairs(set)
% later settings replace earlier ones
s = struct;
for n = 1:2:numel(set), s.(set{n}) = set{n+1}; end
out = namedargs2cell(s);
end
