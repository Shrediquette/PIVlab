%% Tests of piv_rust.image_step (reading and pre-processing in Rust): same images as with MATLAB, and MATLAB does the rest, no GUI
%
% Run with:
%   runtests('unittests/test_core_piv_rust_images.m')

function tests = test_core_piv_rust_images
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
addpath(helper_root());
testCase.TestData.folder = tempname;
mkdir(testCase.TestData.folder);
[X, Y] = meshgrid(1:330, 1:257);
out = simulate.particle_images(ImageSize=[257 330], X=X, Y=Y, U=0*X + 2, V=0*X, Particles=6000, ...
	Diameter=3, DiameterVariation=0.5, SheetThickness=1, PeakIntensity=180, Noise=0.02, Seed=5);
testCase.TestData.img = out.A{1};
end

function teardownOnce(testCase)
rmdir(testCase.TestData.folder, 's');
end

function setup(testCase)
testCase.assumeTrue(piv_rust.available, 'piv_rust.rust_mex does not run on this computer');
end

function test_limits_and_clahe(testCase)
% every grey value must be the same as in MATLAB
rng(3)
images = {testCase.TestData.img, uint16(testCase.TestData.img) * 200, reshape(uint16(0:65535), 256, 256), ...
	uint8(255 * rand(64, 70)), uint16(65535 * rand(5, 401)), uint16(4095 * rand(131, 200)), zeros(80, 90, 'uint8'), ...
	repmat(uint8([10 200]), 60, 40), intmax('uint16') * ones(77, 66, 'uint16'), uint8(255 * rand(16, 16))};
for k = 1:numel(images)
	img = images{k};
	lim = piv_rust.image_step('limits', img);
	testCase.verifyEqual(lim, stretchlim(img), sprintf('limits, image %d', k));
	limits = [lim'; 0 1; 0.1 0.7; sort(rand(20, 2), 2)];
	for tile = [64 50 15 7]
		for n = 1:size(limits, 1)
			tiles = max(round(size(img) / tile), 2);
			reference = adapthisteq(imadjust(img, limits(n, :), []), 'NumTiles', tiles, 'ClipLimit', 0.01, 'NBins', 256, ...
				'Range', 'full', 'Distribution', 'uniform');
			result = piv_rust.image_step('clahe', img, limits(n, :), tile);
			testCase.verifyTrue(isequal(result, reference) && isa(result, class(img)), sprintf('image %d, tile %d, limits %g %g', k, tile, limits(n, :)));
		end
	end
end
end

function test_clahe_that_needs_matlab(testCase)
img = testCase.TestData.img;
testCase.verifyEmpty(piv_rust.image_step('clahe', im2single(img), [0 1], 64));
testCase.verifyEmpty(piv_rust.image_step('clahe', img(1:3, :), [0 1], 64));
testCase.verifyEmpty(piv_rust.image_step('clahe', img, [0.5 0.5], 64));
testCase.verifyEmpty(piv_rust.image_step('clahe', img, [0 1], 0.2));
testCase.verifyEmpty(piv_rust.image_step('clahe', img, [0 1], NaN));
testCase.verifyEmpty(piv_rust.image_step('clahe', cat(3, img, img, img), [0 1], 64));
testCase.verifyEmpty(piv_rust.image_step('clahe', uint8([]), [0 1], 64));
testCase.verifyEmpty(piv_rust.image_step('unknown', img));
% PIVlab calculates these images with MATLAB
testCase.verifyClass(preproc.PIVlab_preproc(in=im2single(img)), 'single');
testCase.verifySize(preproc.PIVlab_preproc(in=cat(3, img, img, img)), size(img));
end

function test_tiff(testCase)
% the same as imread, for files that the Rust version reads and for all others
img = testCase.TestData.img;
large = uint16(img) * 200 + 7;
file = fullfile(testCase.TestData.folder, 'image with spaces äöü.tif');
write = {
	{img, 'Compression', 'none'}, true
	{large, 'Compression', 'none'}, true
	{large, 'Compression', 'none', 'RowsPerStrip', 1}, true
	{large, 'Compression', 'none', 'RowsPerStrip', 1000}, true
	{img, 'Compression', 'packbits'}, false
	{large, 'Compression', 'lzw'}, false
	{img, 'Compression', 'deflate'}, false
	{cat(3, img, img / 2, img), 'Compression', 'none'}, false
	{img > 50, 'Compression', 'none'}, false
	{img, gray(256), 'Compression', 'none'}, false
	};
for k = 1:size(write, 1)
	inputs = write{k, 1};
	if k == 10
		imwrite(inputs{1:2}, file, inputs{3:end});
	else
		imwrite(inputs{1}, file, inputs{2:end});
	end
	testCase.verifyEqual(~isempty(piv_rust.image_step('tiff', file, [])), write{k, 2}, sprintf('file %d', k));
	testCase.verifyEqual(import.imread_wrapper(file, 1, []), imread(file), sprintf('file %d', k));
	for rows = {[1 128], [130 257], [7 7]}
		testCase.verifyEqual(import.imread_wrapper(file, 1, rows{1}), imread(file, 1, 'PixelRegion', {rows{1}, [1 Inf]}), sprintf('file %d, some rows', k));
	end
end
% several images in one file
imwrite(img, file, 'Compression', 'none');
imwrite(255 - img, file, 'Compression', 'none', 'WriteMode', 'append');
testCase.verifyEqual(import.imread_wrapper(file, 1, []), img);
testCase.verifyEqual(import.imread_wrapper(file, 2, []), 255 - img);
end

function test_special_tiff_files(testCase)
% written with other settings: imread decides
img = testCase.TestData.img;
file = fullfile(testCase.TestData.folder, 'special.tif');
settings = {
	{'Photometric', Tiff.Photometric.MinIsWhite}
	{'Orientation', Tiff.Orientation.BottomLeft}
	{'TileWidth', 64, 'TileLength', 64}
	{'SampleFormat', Tiff.SampleFormat.Int}
	};
for mode = {'w', 'w8'}
	for k = 1:numel(settings)
		t = Tiff(file, mode{1});
		tags = struct('ImageLength', size(img, 1), 'ImageWidth', size(img, 2), 'BitsPerSample', 8, 'SamplesPerPixel', 1, ...
			'Photometric', Tiff.Photometric.MinIsBlack, 'Compression', Tiff.Compression.None, 'PlanarConfiguration', Tiff.PlanarConfiguration.Chunky);
		for n = 1:2:numel(settings{k})
			tags.(settings{k}{n}) = settings{k}{n + 1};
		end
		data = img;
		if k == 4, data = int8(img / 2); end
		t.setTag(tags);
		t.write(data);
		t.close();
		testCase.verifyEmpty(piv_rust.image_step('tiff', file, []), sprintf('%s, file %d', mode{1}, k));
		testCase.verifyEqual(import.imread_wrapper(file, 1, []), imread(file), sprintf('%s, file %d', mode{1}, k));
	end
end
end

function test_damaged_tiff_files(testCase)
% must not crash. The same error as with imread
img = testCase.TestData.img;
file = fullfile(testCase.TestData.folder, 'damaged.tif');
imwrite(img, file, 'Compression', 'none');
fid = fopen(file); bytes = fread(fid, Inf, '*uint8'); fclose(fid);
rng(1)
for k = 1:300
	part = bytes;
	if k <= 50
		part = part(1:randi(numel(part)));
	else % wrong numbers in the header or in the list of the properties at the end
		places = [1:8, numel(part)-250:numel(part)];
		part(places(randi(numel(places), 1, 3))) = randi(256, 1, 3) - 1;
	end
	fid = fopen(file, 'w'); fwrite(fid, part); fclose(fid);
	piv_rust.image_step('tiff', file, []);
	piv_rust.image_step('tiff', file, [5 60]);
end
testCase.verifyEmpty(piv_rust.image_step('tiff', fullfile(testCase.TestData.folder, 'missing.tif'), []));
testCase.verifyError(@() import.imread_wrapper(fullfile(testCase.TestData.folder, 'missing.tif'), 1, []), 'MATLAB:imagesci:imread:fileDoesNotExist');
imwrite(img, file, 'Compression', 'none');
testCase.verifyEmpty(piv_rust.image_step('tiff', file, [200 258]), 'more rows than the image has');
end

function test_rectify(testCase)
rng(2)
[x, y] = meshgrid(single(-3:0.93:335), single(-2:0.97:260));
x = x + 0.4 * rand(size(x), 'single'); y = y + 0.01 * x;
x(1:4) = [1 330 NaN 165]; y(1:4) = [1 257 5 257];
for img = {testCase.TestData.img, uint16(testCase.TestData.img) * 200}
	reference = im2uint16(interp2(im2single(img{1}), x, y, 'cubic', 0));
	result = piv_rust.image_step('rectify', img{1}, x, y);
	testCase.verifyClass(result, 'uint16');
	testCase.verifyLessThanOrEqual(max(abs(double(result(:)) - double(reference(:)))), 1);
	testCase.verifyEqual(stereo.rectify_map(img{1}, struct('x', x, 'y', y)), result);
end
testCase.verifyEmpty(piv_rust.image_step('rectify', testCase.TestData.img, double(x), y));
testCase.verifyClass(stereo.rectify_map(im2single(testCase.TestData.img), struct('x', x, 'y', y)), 'single');
end
