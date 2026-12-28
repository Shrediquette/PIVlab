%% Tests of piv.piv_FFTlsm (FFT + adaptive least squares matching) with synthetic images, no GUI
%
% Run with:
%   runtests('unittests/test_core_piv_fftlsm.m')

function tests = test_core_piv_fftlsm
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
addpath(helper_root());
[X, Y] = meshgrid(1:320, 1:256);
U = 3.3 + 1.2 * sin(2*pi*Y / 128); % displacement with strong gradients
V = -1.7 + zeros(size(Y));
out = simulate.particle_images(ImageSize=[256 320], X=X, Y=Y, U=U, V=V, Particles=8000, ...
	Diameter=3, DiameterVariation=0.5, SheetThickness=1, PeakIntensity=180, Noise=0, Seed=5);
testCase.TestData.A = out.A{1};
testCase.TestData.B = out.B{1};
testCase.TestData.U = U;
testCase.TestData.V = V;
end

function test_more_accurate_than_fftmulti(testCase)
D = testCase.TestData;
[x, y, u, v] = piv.piv_FFTmulti(image1=D.A, image2=D.B, interrogationarea=64, step=32, passes=2, int2=32);
[x2, y2, u2, v2, typevector, corr, second_u, second_v, error_map, window_map] = piv.piv_FFTlsm( ...
	image1=D.A, image2=D.B, interrogationarea=64, step=32, passes=2, int2=32);
testCase.verifyEqual(double(x2), double(x), 'the vector positions of piv_FFTmulti');
testCase.verifyEqual(double(y2), double(y), 'the vector positions of piv_FFTmulti');
fft_error = rms_error(D, x, y, u, v);
lsm_error = rms_error(D, x2, y2, u2, v2);
testCase.verifyLessThan(lsm_error, 0.7 * fft_error);
testCase.verifyLessThan(lsm_error, 0.06);
testCase.verifyTrue(all(typevector(:) == 1));
testCase.verifyGreaterThan(median(corr(:)), 0.9);
testCase.verifySize(second_u, size(u2));
testCase.verifySize(second_v, size(u2));
testCase.verifyGreaterThan(min(error_map(:)), 0);
testCase.verifyTrue(all(ismember(window_map(:), [0 24 32 48])));
[~, ~, ~, ~, ~, ~, ~, ~, ~, window_map] = piv.piv_FFTlsm(image1=D.A, image2=D.B, interrogationarea=64, step=32, passes=3, int2=32, int3=16);
testCase.verifyTrue(all(ismember(window_map(:), [0 16 24])));
end

function test_passes_and_image_types(testCase)
D = testCase.TestData;
sizes = {64, [], [], []; 64, 32, [], []; 64, 32, 16, []; 64, 48, 32, 16};
last_step = [32 16 8 8];
for k = 1:4
	[x, y, u, v] = piv.piv_FFTlsm(image1=D.A, image2=D.B, interrogationarea=64, step=32, passes=k, ...
		int2=sizes{k,2}, int3=sizes{k,3}, int4=sizes{k,4});
	testCase.verifyEqual(double(x(1,2) - x(1,1)), last_step(k));
	testCase.verifyLessThan(rms_error(D, x, y, u, v), 0.12, sprintf('%d passes', k));
end
[~, ~, u8] = piv.piv_FFTlsm(image1=D.A, image2=D.B, interrogationarea=64, passes=2, int2=32);
[~, ~, u16] = piv.piv_FFTlsm(image1=im2uint16(D.A), image2=im2uint16(D.B), interrogationarea=64, passes=2, int2=32);
[~, ~, ud] = piv.piv_FFTlsm(image1=im2double(D.A), image2=im2double(D.B), interrogationarea=64, passes=2, int2=32);
testCase.verifyEqual(u16, u8, 'AbsTol', single(1e-3));
testCase.verifyEqual(ud, u8, 'AbsTol', single(1e-3));
end

function test_mask_and_roi(testCase)
D = testCase.TestData;
masked = false(size(D.A));
masked(100:180, 120:220) = true;
roi = [21 11 250 220];
[x, y, ~, ~, typevector] = piv.piv_FFTmulti(image1=D.A, image2=D.B, interrogationarea=64, step=32, passes=2, int2=32, ...
	mask_inpt=masked, roi_inpt=roi);
[x2, y2, u2, v2, typevector2] = piv.piv_FFTlsm(image1=D.A, image2=D.B, interrogationarea=64, step=32, passes=2, int2=32, ...
	mask_inpt=masked, roi_inpt=roi);
testCase.verifyEqual(double(x2), double(x));
testCase.verifyEqual(double(y2), double(y));
testCase.verifyEqual(double(typevector2), double(typevector));
testCase.verifyTrue(any(typevector2(:) == 0));
testCase.verifyTrue(all(isnan(u2(typevector2 == 0))) && all(isnan(v2(typevector2 == 0))));
testCase.verifyLessThan(rms_error(D, x2, y2, u2, v2), 0.12);
end

function test_images_without_particles(testCase)
black = zeros(200, 'uint8');
[~, ~, u, v] = piv.piv_FFTlsm(image1=black, image2=black, interrogationarea=64, step=32, passes=2, int2=32);
testCase.verifyTrue(all(isnan(u(:))) && all(isnan(v(:))));
end

function test_constant_area(testCase)
% one grey value in a part of the images: no vectors there, the other vectors stay correct
D = testCase.TestData;
D.A(:, 161:end) = 16;
D.B(:, 161:end) = 16;
for use_gpu = [0 1] % without a graphics card, both use the processor
	[x, y, u, v] = piv.piv_FFTlsm(image1=D.A, image2=D.B, interrogationarea=64, step=32, passes=3, int2=32, int3=16, ...
		use_gpu=use_gpu);
	testCase.verifyTrue(all(isnan(u(x > 190))) && all(isnan(v(x > 190))), sprintf('use_gpu %d', use_gpu));
	good = x(1, :) > 20 & x(1, :) < 130;
	testCase.verifyLessThan(rms_error(D, x(:, good), y(:, good), u(:, good), v(:, good)), 0.12);
end
end

function test_area_too_small(testCase)
D = testCase.TestData;
id = '';
try
	piv.piv_FFTlsm(image1=D.A(1:80,1:80), image2=D.B(1:80,1:80), interrogationarea=64, step=32, passes=2, int2=32);
catch ME
	id = ME.identifier;
end
testCase.verifyEqual(id, 'PIVlab:areaTooSmall');
end

function test_graphics_card(testCase)
% same result as the processor
testCase.assumeTrue(piv.gpu_available, 'no supported graphics card');
D = testCase.TestData;
for k = 1:3
	[~, ~, u, v, ~, corr] = piv.piv_FFTlsm(image1=D.A, image2=D.B, interrogationarea=64, step=32, passes=k, int2=32, int3=16);
	[~, ~, ug, vg, ~, corr_g] = piv.piv_FFTlsm(image1=D.A, image2=D.B, interrogationarea=64, step=32, passes=k, int2=32, int3=16, use_gpu=1);
	testCase.verifyClass(ug, 'single'); % not a gpuArray
	testCase.verifyClass(corr_g, class(corr));
	testCase.verifyEqual(ug, u, 'AbsTol', single(2e-3));
	testCase.verifyEqual(vg, v, 'AbsTol', single(2e-3));
end
end

function e = rms_error(D, x, y, u, v)
du = double(u) - interp2(D.U, double(x), double(y));
dv = double(v) - interp2(D.V, double(x), double(y));
d = [du(:); dv(:)];
e = sqrt(mean(d.^2, 'omitnan'));
end
