% piv_rust.piv_FFTlsm and piv.piv_FFTlsm with 5120 x 5120 px (simulated particles, known displacement): time, error, memory. Run it alone.
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);
n = 5120;
[X, Y] = meshgrid(1:n, 1:n);
U = 3.3 + 1.2 * sin(2*pi*Y / 700);
V = -1.7 + 0.8 * cos(2*pi*X / 500);
tic
o = simulate.particle_images(ImageSize=[n n], X=X, Y=Y, U=U, V=V, Particles=round(n*n/10), Diameter=3, ...
    DiameterVariation=0.5, SheetThickness=1, PeakIntensity=180, Noise=0.02, Seed=5);
A = o.A{1}; B = o.B{1};
fprintf('images %s, %.0f s to simulate\n', class(A), toc)
clear X Y U V o
for passes = [2 3]
    s = {'image1', A, 'image2', B, 'interrogationarea', 64, 'step', 32, 'passes', passes, 'int2', 32, 'int3', 16};
    [~, ~, ~, ~] = piv_rust.piv_FFTlsm(s{:});
    t = zeros(1, 5);
    for k = 1:5, tic; [x, y, u, v] = piv_rust.piv_FFTlsm(s{:}); t(k) = toc; end
    show('Rust', passes, median(t), x, y, u, v)
    [~, ~, ~, ~] = piv_rust.piv_FFTlsm(s{:}, 'use_gpu', 1);
    t = zeros(1, 5);
    for k = 1:5, tic; [x, y, uc, vc] = piv_rust.piv_FFTlsm(s{:}, 'use_gpu', 1); t(k) = toc; end
    show('Rust card', passes, median(t), x, y, uc, vc)
    tic; [x, y, um, vm] = piv.piv_FFTlsm(s{:}); show('MATLAB', passes, toc, x, y, um, vm)
    difference('Rust - MATLAB', u, v, um, vm)
    difference('Rust card - MATLAB', uc, vc, um, vm)
end

% at the end: MATLAB keeps the memory of the graphics card, that would slow down the Rust version
for passes = [2 3]
    s{10} = passes;
    try
        [~, ~, ~, ~] = piv.piv_FFTlsm(s{:}, 'use_gpu', 1);
        tic; [x, y, ug, vg] = piv.piv_FFTlsm(s{:}, 'use_gpu', 1); show('MATLAB card', passes, toc, x, y, ug, vg)
    catch err
        fprintf('   graphics card: %s\n', err.message)
    end
end

function difference(name, u, v, um, vm)
d = hypot(double(u) - double(um), double(v) - double(vm));
fprintf('   %s: median %.1e, max %.1e px, > 0.01 px: %d, NaN different: %d\n', name, median(d(:), 'omitnan'), max(d(:)), nnz(d > 0.01), nnz(isnan(u) ~= isnan(um)))
end

function show(name, passes, t, x, y, u, v)
e = hypot(double(u) - (3.3 + 1.2 * sin(2*pi*double(y) / 700)), double(v) - (-1.7 + 0.8 * cos(2*pi*double(x) / 500)));
fprintf('%-12s %d passes: %6.2f s, %d vectors, NaN %d, median error to the truth %.4f px\n', name, passes, t, numel(u), nnz(isnan(u)), median(e(:), 'omitnan'))
end
