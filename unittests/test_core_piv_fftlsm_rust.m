%% Tests of piv_rust.piv_FFTlsm (piv_rust.rust_mex): same results as piv.piv_FFTlsm, no crash with unusual inputs, no GUI
%
% Run with:
%   runtests('unittests/test_core_piv_fftlsm_rust.m')

function tests = test_core_piv_fftlsm_rust
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
addpath(helper_root());
[X, Y] = meshgrid(1:320, 1:256);
U = 3.3 + 1.2 * sin(2*pi*Y / 128);
V = -1.7 + 0.8 * cos(2*pi*X / 90);
out = simulate.particle_images(ImageSize=[256 320], X=X, Y=Y, U=U, V=V, Particles=8000, ...
	Diameter=3, DiameterVariation=0.5, SheetThickness=1, PeakIntensity=180, Noise=0.02, Seed=5);
testCase.TestData.A = out.A{1};
testCase.TestData.B = out.B{1};
end

function setup(testCase)
testCase.assumeTrue(piv_rust.available, 'piv_rust.rust_mex does not run on this computer');
end

function test_same_result_as_matlab(testCase)
masked = false(size(testCase.TestData.A));
masked(100:180, 120:220) = true;
cases = {
	{'interrogationarea', 64}
	{'interrogationarea', 64, 'step', 32, 'passes', 2, 'int2', 32}
	{'interrogationarea', 64, 'step', 32, 'passes', 3, 'int2', 32, 'int3', 16}
	{'interrogationarea', 64, 'step', 32, 'passes', 4, 'int2', 48, 'int3', 24, 'int4', 12}
	{'interrogationarea', 48, 'step', 13, 'passes', 2, 'int2', 20, 'mask_auto', 1}
	{'interrogationarea', 64, 'passes', 2}
	{'interrogationarea', 100, 'step', 50, 'passes', 3, 'int2', 40, 'int3', 20}
	{'interrogationarea', 104, 'step', 52, 'passes', 4, 'int2', 74, 'int3', 44, 'int4', 34}
	{'interrogationarea', 128, 'step', 64, 'passes', 3, 'int2', 64, 'int3', 32}
	{'interrogationarea', 64, 'step', 32, 'passes', 2, 'int2', 32, 'mask_inpt', masked, 'roi_inpt', [21 11 250 220]}
	{'interrogationarea', 64, 'step', 32, 'passes', 2, 'int2', 32, 'matching_passes', 1}
	};
for use_gpu = 0:piv_rust.gpu_available
	for k = 1:numel(cases)
		compare(testCase, testCase.TestData.A, testCase.TestData.B, cases{k}, sprintf('case %d, graphics card %d', k, use_gpu), 0.01, use_gpu);
	end
end
end

function test_image_types(testCase)
D = testCase.TestData;
s = {'interrogationarea', 64, 'passes', 2, 'int2', 32};
compare(testCase, im2uint16(D.A), im2uint16(D.B), s, 'uint16');
compare(testCase, im2single(D.A), im2single(D.B), s, 'single');
compare(testCase, im2double(D.A), im2double(D.B), s, 'double');
end

function test_odd_window(testCase)
D = testCase.TestData;
testCase.verifyEqual(helper_error_id('piv_rust.piv_FFTlsm', 'image1', D.A, 'image2', D.B, 'interrogationarea', 33, 'step', 16), 'PIVlab:notInRust');
end

function test_unusual_images(testCase)
% must not crash, and no vectors without particles
s = {'interrogationarea', 64, 'step', 32, 'passes', 3, 'int2', 32, 'int3', 16};
images = {zeros(200, 'uint8'), 200 * ones(200, 'uint8'), nan(200, 'single')};
for use_gpu = 0:1
	for k = 1:numel(images)
		[~, ~, u, v] = piv_rust.piv_FFTlsm('image1', images{k}, 'image2', images{k}, s{:}, 'use_gpu', use_gpu);
		testCase.verifyTrue(all(isnan(u(:))) && all(isnan(v(:))), sprintf('image %d, graphics card %d', k, use_gpu));
	end
end
masked = true(size(testCase.TestData.A)); % everything masked
[~, ~, u, ~, typevector] = piv_rust.piv_FFTlsm('image1', testCase.TestData.A, 'image2', testCase.TestData.B, s{:}, 'mask_inpt', masked);
testCase.verifyTrue(all(isnan(u(:))) && all(typevector(:) == 0));
end

function test_constant_area(testCase)
D = testCase.TestData;
D.A(:, 161:end) = 16;
D.B(:, 161:end) = 16;
s = {'interrogationarea', 64, 'step', 32, 'passes', 3, 'int2', 32, 'int3', 16};
for use_gpu = 0:1
	[x, ~, u] = piv_rust.piv_FFTlsm('image1', D.A, 'image2', D.B, s{:}, 'use_gpu', use_gpu);
	testCase.verifyTrue(all(isnan(u(x > 190))), sprintf('graphics card %d', use_gpu));
end
compare(testCase, D.A, D.B, s, 'constant area', 0.02); % at the border, piv_FFTlsm itself has a rounding error of 0.01 px
ramp = repmat(uint8(1:256)', 1, 320); % no peak in the correlation
compare(testCase, ramp, ramp, s, 'ramp');
end

function test_wrong_inputs(testCase)
% normal MATLAB errors
D = testCase.TestData;
testCase.verifyEqual(helper_error_id('piv_rust.piv_FFTlsm', 'image1', D.A(1:80,1:80), 'image2', D.B(1:80,1:80), ...
	'interrogationarea', 64, 'step', 32, 'passes', 2, 'int2', 32), 'PIVlab:areaTooSmall');
good = {'lsm', D.A, D.B, [], [64 32], 32, [0 2], 4, 0};
wrong = {1, 'text'; 1, 1; 1, 'fft'; 2, 'text'; 2, D.A(1:100, :); 2, []; 2, complex(double(D.A)); 2, sparse(double(D.A)); 4, true(3); 4, double(D.A); ...
	5, [64 31]; 5, []; 5, NaN; 5, [64 32 16 16 16]; 5, 1024; 6, 0; 6, 1.5; 6, NaN; 6, 'a'; 6, 5000; 7, [0 0]; 7, 0; 7, []; 8, 0; 8, []; 9, []};
for k = 1:size(wrong, 1)
	inputs = good;
	inputs{wrong{k, 1}} = wrong{k, 2};
	testCase.verifyEqual(helper_error_id('piv_rust.rust_mex', inputs{:}), 'PIVlab:rust_mex', sprintf('wrong input %d', k));
end
testCase.verifyEqual(helper_error_id('piv_rust.rust_mex', 1), 'PIVlab:rust_mex');
end

function test_large_images_and_change_of_size(testCase)
% the graphics card keeps its memory between the calls: large, small and large images
testCase.assumeTrue(piv_rust.gpu_available, 'no suitable graphics card');
D = testCase.TestData;
s = {'interrogationarea', 64, 'step', 32, 'passes', 3, 'int2', 32, 'int3', 16};
large1 = repmat(D.A, 8, 6);
large2 = repmat(D.B, 8, 6);
[~, ~, u1] = piv_rust.piv_FFTlsm('image1', large1, 'image2', large2, s{:}, 'use_gpu', 1);
compare(testCase, D.A, D.B, s, 'after a large image', 0.01, 1);
[~, ~, u2] = piv_rust.piv_FFTlsm('image1', large1, 'image2', large2, s{:}, 'use_gpu', 1);
testCase.verifyEqual(u2, u1);
u = piv_rust.piv_FFTlsm('image1', large1, 'image2', large2, s{:});
testCase.verifySize(u, size(u1));
end

function test_image_in_parts(testCase)
% More than 2.5 million pixels: the graphics card can calculate the image in parts (use_gpu = 2), exactly the same as the whole image
testCase.assumeTrue(piv_rust.gpu_available, 'no suitable graphics card');
A = repmat(testCase.TestData.A, 7, 6);
B = repmat(testCase.TestData.B, 7, 6);
masked = false(size(A));
masked(300:600, 500:1500) = true;
cases = {
	{'interrogationarea', 64, 'step', 32, 'passes', 3, 'int2', 32, 'int3', 16}
	{'interrogationarea', 128, 'step', 64, 'passes', 2, 'int2', 64, 'mask_inpt', masked}
	};
for k = 1:2
	for type = 1:2
		if type == 2 % other way to the graphics card
			A = single(A) / 255;
			B = single(B) / 255;
		end
		g = cell(1, 10);
		p = cell(1, 10);
		[g{:}] = piv_rust.piv_FFTlsm('image1', A, 'image2', B, cases{k}{:}, 'use_gpu', 1);
		[p{:}] = piv_rust.piv_FFTlsm('image1', A, 'image2', B, cases{k}{:}, 'use_gpu', 2);
		testCase.verifyEqual(p, g, sprintf('case %d, type %d', k, type));
	end
	A = repmat(testCase.TestData.A, 7, 6);
	B = repmat(testCase.TestData.B, 7, 6);
end
end

function compare(testCase, A, B, s, name, limit, use_gpu)
if nargin < 6, limit = 0.01; end
if nargin < 7, use_gpu = 0; end
m = cell(1, 10);
r = cell(1, 10);
[m{:}] = piv.piv_FFTlsm('image1', A, 'image2', B, s{:});
[r{:}] = piv_rust.piv_FFTlsm('image1', A, 'image2', B, s{:}, 'use_gpu', use_gpu);
tolerance = [0 0 limit limit 0 0.001 0.05 0.05 0.005 0];
for k = 1:10
	testCase.verifyClass(r{k}, class(m{k}), name);
	testCase.verifyEqual(r{k}, m{k}, 'AbsTol', cast(tolerance(k), 'like', m{k}), sprintf('%s, output %d', name, k));
end
end
