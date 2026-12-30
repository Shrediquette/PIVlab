% Where do piv.piv_FFTlsm_rust and piv.piv_FFTlsm differ? Reference: MATLAB on the processor against MATLAB on the graphics card
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);
for i = 1:3
    A = imread(fullfile(root, 'Example_data', sprintf('Jet_%04dA.jpg', i))); A = A(:, :, 1);
    B = imread(fullfile(root, 'Example_data', sprintf('Jet_%04dB.jpg', i))); B = B(:, :, 1);
    set = {'image1', A, 'image2', B, 'interrogationarea', 64, 'step', 32, 'passes', 3, 'int2', 32, 'int3', 16};
    [x, y, u, v] = piv.piv_FFTlsm(set{:});
    [~, ~, ur, vr] = piv.piv_FFTlsm_rust(set{:});
    [~, ~, ug, vg] = piv.piv_FFTlsm(set{:}, 'use_gpu', 1);
    bright = zeros(size(x)); % brightest pixel in 32 x 32 px around every vector
    top = imdilate(A, ones(32));
    for k = 1:numel(x), bright(k) = top(min(y(k), end), min(x(k), end)); end
    show('Rust', hypot(u - ur, v - vr), isnan(u) ~= isnan(ur), bright)
    show('graphics card', hypot(u - ug, v - vg), isnan(u) ~= isnan(ug), bright)
end

function show(name, d, lost, bright)
off = d > 0.1;
fprintf('%-14s >0.01 px %6.3f%%, >0.1 px %6.3f%%, NaN different %3d | brightest pixel nearby: all vectors %3d (median), >0.1 px: median %3d, max. %3d; vectors >0.1 px with brightness > 40: %d of %d\n', ...
    name, 100*mean(d(:) > 0.01), 100*mean(off(:)), nnz(lost), round(median(bright(:))), round(median(bright(off))), max([0; bright(off)]), nnz(off & bright > 40), nnz(bright > 40))
end
