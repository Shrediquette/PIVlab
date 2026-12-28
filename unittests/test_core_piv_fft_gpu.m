function tests = test_core_piv_fft_gpu
% Tests for piv.piv_FFTmulti with use_gpu = 1 (piv.fft_pass_gpu): same results as with the processor
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
testCase.assumeTrue(piv.gpu_available, 'no supported graphics card');
[x, y] = meshgrid(1:320, 1:300);
u = 2.3 + 1.5 * sin(2*pi*y/150);
v = -1.2 + 0.004 * x;
out = simulate.particle_images(ImageSize=[300 320], X=x, Y=y, U=u, V=v, Particles=5000, SheetThickness=20, ...
    Diameter=3, Noise=0.001, Seed=4);
testCase.TestData.A = out.A{1};
testCase.TestData.B = out.B{1};
end

function compare(testCase, varargin)
A = testCase.TestData.A;
B = testCase.TestData.B;
s = [{'image1', A, 'image2', B, 'interrogationarea', 64, 'step', 32, 'int2', 32, 'int3', 16, 'int4', 16}, varargin];
p = cell(1, 11);
g = cell(1, 11);
[p{:}] = piv.piv_FFTmulti(s{:});
[g{:}] = piv.piv_FFTmulti(s{:}, 'use_gpu', 1);
testCase.verifyEqual(g([1 2 5 8]), p([1 2 5 8])); % positions and mask
for k = [3 4]
    testCase.verifyClass(g{k}, class(p{k}));      % not a gpuArray
    testCase.verifyEqual(isnan(g{k}), isnan(p{k}));
    testCase.verifyLessThan(max(abs(g{k}(:) - p{k}(:))), 0.005);
end
for k = [9 10] % second peak: two peaks can have almost the same height
    d = abs(g{k}(:) - p{k}(:));
    d = d(abs(p{k}(:)) < 32); % larger values are not a peak, only a failed Gauss fit (next to the first peak)
    testCase.verifyLessThan(mean(d > 0.01), 0.02);
end
testCase.verifyClass(g{6}, class(p{6}));
testCase.verifyEqual(g{6}, p{6}, 'AbsTol', cast(1e-3, 'like', p{6}));
testCase.verifyEqual(size(g{7}), size(p{7}));
for k = 1:numel(p{7}) % correlation matrices, 0...255
    testCase.verifyEqual(g{7}{k}, p{7}{k}, 'AbsTol', cast(0.1, 'like', p{7}{k}));
end
testCase.verifyEqual(size(g{11}), size(p{11}));
end

function test_passes(testCase)
for k = 1:4
    compare(testCase, 'passes', k)
end
end

function test_robustness(testCase)
for k = 1:3
    [imdeform, repeat, do_pad] = piv.corr_quality_params(k);
    compare(testCase, 'passes', 3, 'imdeform', imdeform, 'repeat', repeat, 'do_linear_correlation', do_pad)
    compare(testCase, 'passes', 1, 'imdeform', imdeform, 'repeat', repeat, 'do_linear_correlation', do_pad)
end
end

function test_other_options(testCase)
compare(testCase, 'passes', 3, 'subpixfinder', 2)
compare(testCase, 'passes', 3, 'mask_auto', 1)
compare(testCase, 'passes', 1, 'mask_auto', 1)
compare(testCase, 'passes', 2, 'repeat_last_pass', 1, 'delta_diff_min', 0.001)
compare(testCase, 'passes', 3, 'do_correlation_matrices', 1)
compare(testCase, 'passes', 2, 'compute_uncertainty', 1)
end

function test_mask_and_roi(testCase)
masked = false(size(testCase.TestData.A));
masked(100:180, 90:200) = true;
compare(testCase, 'passes', 3, 'mask_inpt', masked, 'roi_inpt', [11 21 280 250])
end

function test_constant_area(testCase)
% one grey value in a part of the images: no vectors there, with the processor and with the graphics card
A = testCase.TestData.A;
B = testCase.TestData.B;
A(:, 161:end) = 16;
B(:, 161:end) = 16;
testCase.TestData.A = A;
testCase.TestData.B = B;
compare(testCase, 'passes', 3)
[imdeform, repeat, do_pad] = piv.corr_quality_params(3);
[x, ~, u] = piv.piv_FFTmulti(image1=A, image2=B, interrogationarea=64, step=32, passes=3, int2=32, int3=16, use_gpu=1);
testCase.verifyTrue(all(isnan(u(x > 180))));
testCase.verifyFalse(any(isnan(u(x > 20 & x < 140)), 'all'));
[x, ~, u] = piv.piv_FFTmulti(image1=A, image2=B, interrogationarea=64, step=32, passes=3, int2=32, int3=16, use_gpu=1, ...
    imdeform=imdeform, repeat=repeat, do_linear_correlation=do_pad);
testCase.verifyTrue(all(isnan(u(x > 180))));
end
