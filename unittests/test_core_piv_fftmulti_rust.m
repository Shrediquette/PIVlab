%% Tests of piv_rust.piv_FFTmulti (piv_rust.rust_mex): same results as piv.piv_FFTmulti, no crash with unusual inputs, no GUI
%
% Run with:
%   runtests('unittests/test_core_piv_fftmulti_rust.m')

function tests = test_core_piv_fftmulti_rust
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
three = {'interrogationarea', 64, 'step', 32, 'passes', 3, 'int2', 32, 'int3', 16};
high = [three {'imdeform', '*spline', 'do_linear_correlation', 1}];
cases = {
	{'interrogationarea', 64}
	{'interrogationarea', 32, 'step', 16, 'do_linear_correlation', 1}
	three
	{'interrogationarea', 64, 'step', 32, 'passes', 4, 'int2', 48, 'int3', 24, 'int4', 12}
	{'interrogationarea', 48, 'step', 13, 'passes', 2, 'int2', 20}
	{'interrogationarea', 128, 'step', 64, 'passes', 2, 'int2', 64, 'do_linear_correlation', 1}
	{'interrogationarea', 128, 'step', 32, 'passes', 3, 'int2', 100, 'int3', 48}
	{'interrogationarea', 100, 'step', 50, 'passes', 3, 'int2', 40, 'int3', 20}
	{'interrogationarea', 104, 'step', 52, 'passes', 4, 'int2', 74, 'int3', 44, 'int4', 34} % 37 and 17 are large prime numbers: other method for the FFT
	{'interrogationarea', 100, 'step', 50, 'do_linear_correlation', 1, 'repeat', 1, 'imdeform', '*spline'}
	{'interrogationarea', 64, 'mask_auto', 1}
	[three {'mask_auto', 1}]
	high
	[high {'repeat', 1}]
	[high {'repeat', 1, 'mask_auto', 1, 'passes', 1}]
	[three {'subpixfinder', 2}]
	[three {'repeat_last_pass', 1}]
	[high {'repeat_last_pass', 1, 'delta_diff_min', 0.001}]
	[three {'mask_inpt', masked, 'roi_inpt', [21 11 250 220]}]
	[high {'repeat', 1, 'mask_inpt', masked, 'roi_inpt', [21 11 250 220]}]
	[three {'imdeform_last_pass', '*linear', 'limit_peak_search_area', 0}]
	};
for use_gpu = 0:piv_rust.gpu_available
	for k = 1:numel(cases)
		compare(testCase, testCase.TestData.A, testCase.TestData.B, cases{k}, sprintf('case %d, graphics card %d', k, use_gpu), use_gpu);
	end
end
end

function test_image_types(testCase)
D = testCase.TestData;
s = {'interrogationarea', 64, 'passes', 2, 'int2', 32};
compare(testCase, im2uint16(D.A), im2uint16(D.B), s, 'uint16', 0);
compare(testCase, im2single(D.A), im2single(D.B), s, 'single', 0);
compare(testCase, im2double(D.A), im2double(D.B), s, 'double', 0);
end

function test_options_that_need_matlab(testCase)
% piv.uses_rust chooses the MATLAB version for them
D = testCase.TestData;
options = {{'compute_uncertainty', 1}, {'do_correlation_matrices', 1}, {'interrogationarea', 33, 'step', 16}, {'passes', 2, 'int2', 128}, {'repeat_last_pass', 1}};
for k = 1:numel(options)
	id = helper_error_id('piv_rust.piv_FFTmulti', 'image1', D.A, 'image2', D.B, 'interrogationarea', 64, 'step', 32, options{k}{:});
	testCase.verifyEqual(id, 'PIVlab:notInRust', sprintf('option %d', k));
end
end

function test_unusual_images(testCase)
% must not crash, and no vectors without particles
s = {'interrogationarea', 64, 'step', 32, 'passes', 3, 'int2', 32, 'int3', 16, 'show_warnings', 0};
high = {'imdeform', '*spline', 'do_linear_correlation', 1, 'repeat', 1, 'repeat_last_pass', 1};
images = {zeros(200, 'uint8'), 200 * ones(200, 'uint8'), nan(200, 'single'), repmat(uint8(1:200)', 1, 200)};
for use_gpu = 0:1
	for k = 1:numel(images)
		[~, ~, u, v] = piv_rust.piv_FFTmulti('image1', images{k}, 'image2', images{k}, s{:}, 'use_gpu', use_gpu);
		testCase.verifyTrue(all(isnan(u(:))) && all(isnan(v(:))), sprintf('image %d, graphics card %d', k, use_gpu));
		[~, ~, u, v] = piv_rust.piv_FFTmulti('image1', images{k}, 'image2', images{k}, s{:}, high{:}, 'use_gpu', use_gpu);
		testCase.verifyTrue(all(isnan(u(:))) && all(isnan(v(:))), sprintf('extreme, image %d, graphics card %d', k, use_gpu));
	end
end
masked = true(size(testCase.TestData.A)); % everything masked
[~, ~, u, ~, typevector, correlation_map] = piv_rust.piv_FFTmulti('image1', testCase.TestData.A, 'image2', testCase.TestData.B, s{:}, 'mask_inpt', masked);
testCase.verifyTrue(all(isnan(u(:))) && all(typevector(:) == 0) && all(correlation_map(:) == 0));
end

function test_constant_area(testCase)
D = testCase.TestData;
D.A(:, 161:end) = 16;
D.B(:, 161:end) = 16;
s = {'interrogationarea', 64, 'step', 32, 'passes', 3, 'int2', 32, 'int3', 16};
for use_gpu = 0:1
	[x, ~, u] = piv_rust.piv_FFTmulti('image1', D.A, 'image2', D.B, s{:}, 'use_gpu', use_gpu, 'show_warnings', 0);
	testCase.verifyTrue(all(isnan(u(x > 190))), sprintf('graphics card %d', use_gpu));
	testCase.verifyLessThan(nnz(isnan(u(x < 140))), 0.05 * nnz(x < 140), sprintf('graphics card %d', use_gpu));
end
end

function test_smallest_image(testCase)
D = testCase.TestData;
s = {'interrogationarea', 64, 'step', 32, 'passes', 2, 'int2', 32};
for use_gpu = 0:piv_rust.gpu_available
	compare(testCase, D.A(1:64, 1:64), D.B(1:64, 1:64), {'interrogationarea', 64}, 'one window', use_gpu);
	compare(testCase, D.A(1:96, 1:97), D.B(1:96, 1:97), s, '2 x 2 windows', use_gpu);
end
testCase.verifyEqual(helper_error_id('piv_rust.piv_FFTmulti', 'image1', D.A(1:80,1:80), 'image2', D.B(1:80,1:80), s{:}), 'PIVlab:areaTooSmall');
end

function test_wrong_inputs(testCase)
% normal MATLAB errors
D = testCase.TestData;
good = {'fft', D.A, D.B, [], [64 32], 32, [0 1 0 0 0 0.025 0 1 0], 4, 0};
piv_rust.rust_mex(good{:});
wrong = {5, [32 64]; 5, [64 4096]; 5, 512; 6, 65; 7, [0 1 0 1 0 0 0 1 0]; 7, zeros(1, 8); 7, single(zeros(1, 9))};
for k = 1:size(wrong, 1)
	inputs = good;
	inputs{wrong{k, 1}} = wrong{k, 2};
	testCase.verifyEqual(helper_error_id('piv_rust.rust_mex', inputs{:}), 'PIVlab:rust_mex', sprintf('wrong input %d', k));
end
end

function test_large_images_and_change_of_algorithm(testCase)
% both algorithms use the same memory of the graphics card
testCase.assumeTrue(piv_rust.gpu_available, 'no suitable graphics card');
D = testCase.TestData;
s = {'interrogationarea', 64, 'step', 32, 'passes', 3, 'int2', 32, 'int3', 16};
large = {'image1', repmat(D.A, 8, 6), 'image2', repmat(D.B, 8, 6), s{:}, 'use_gpu', 1}; %#ok<CCAT>
[~, ~, u1] = piv_rust.piv_FFTmulti(large{:});
piv_rust.piv_FFTlsm('image1', D.A, 'image2', D.B, s{:}, 'use_gpu', 1);
compare(testCase, D.A, D.B, s, 'after another algorithm', 1);
piv_rust.release_gpu
[~, ~, u2] = piv_rust.piv_FFTmulti(large{:});
testCase.verifyEqual(u2, u1);
end

function test_image_in_parts(testCase)
% More than 2.5 million pixels: the graphics card can calculate the image in parts (use_gpu = 2), without errors at their edges
testCase.assumeTrue(piv_rust.gpu_available, 'no suitable graphics card');
A = repmat(testCase.TestData.A, 7, 6);
B = repmat(testCase.TestData.B, 7, 6);
masked = false(size(A));
masked(300:600, 500:1500) = true;
s = {'interrogationarea', 64, 'step', 32, 'passes', 3, 'int2', 32, 'int3', 16, 'mask_inpt', masked};
options = {{}, {'do_linear_correlation', 1, 'repeat', 1, 'imdeform', '*spline'}};
for k = 1:2
	for type = 1:2
		if type == 2 % other way to the graphics card
			A = single(A) / 255;
			B = single(B) / 255;
		end
		r = cell(1, 5);
		g = cell(1, 5);
		[r{:}] = piv_rust.piv_FFTmulti('image1', A, 'image2', B, s{:}, options{k}{:});
		[g{:}] = piv_rust.piv_FFTmulti('image1', A, 'image2', B, s{:}, options{k}{:}, 'use_gpu', 1);
		name = sprintf('options %d, type %d', k, type);
		p = cell(1, 5);
		[p{:}] = piv_rust.piv_FFTmulti('image1', A, 'image2', B, s{:}, options{k}{:}, 'use_gpu', 2);
		testCase.verifyEqual(p, g, name); % exactly the same as the whole image
		testCase.verifyEqual(g([1 2 5]), r([1 2 5]), name);
		d = max(abs(g{3} - r{3}), abs(g{4} - r{4}));
		testCase.verifyLessThan(max(median(d, 1, 'omitnan')), 1e-3, name); % every column of vectors
		testCase.verifyLessThan(mean(d(:) > 0.01), 0.002, name);
	end
	A = repmat(testCase.TestData.A, 7, 6);
	B = repmat(testCase.TestData.B, 7, 6);
end
end

function compare(testCase, A, B, s, name, use_gpu)
m = cell(1, 11);
r = cell(1, 11);
[m{:}] = piv.piv_FFTmulti('image1', A, 'image2', B, s{:});
[r{:}] = piv_rust.piv_FFTmulti('image1', A, 'image2', B, s{:}, 'use_gpu', use_gpu);
for k = [1 2 5]
	testCase.verifyEqual(r{k}, m{k}, sprintf('%s, output %d', name, k));
end
for k = [3 4]
	testCase.verifyEqual(r{k}, m{k}, 'AbsTol', single(0.005), sprintf('%s, output %d', name, k));
end
testCase.verifyEqual(r{6}, single(m{6}), 'AbsTol', single(0.001), [name ', correlation coefficient']);
for k = [9 10] % second peak: sometimes, several peaks have the same height
	different = isnan(r{k}) ~= isnan(m{k}) | abs(r{k} - m{k}) > 0.01;
	testCase.verifyLessThanOrEqual(nnz(different), 1 + 0.01 * numel(different), sprintf('%s, output %d', name, k));
end
end
