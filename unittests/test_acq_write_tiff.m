function tests = test_acq_write_tiff
%TEST_ACQ_WRITE_TIFF PIVlab_capture_write_tiff (fast TIFF writer of the camera recordings) gives the same
%images as imwrite(...,'compression','none'): 8 and 16 bit, any size, several sizes after each other.
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
testCase.TestData.folder = tempname;
mkdir(testCase.TestData.folder);
addpath(fullfile(helper_root, 'PIVlab_capture_resources'));
end

function teardownOnce(testCase)
rmdir(testCase.TestData.folder, 's');
end

function test_8bit(testCase)
img = uint8(randi(255, 1080, 1920));
file = fullfile(testCase.TestData.folder, 'a8.tif');
PIVlab_capture_write_tiff(img, file);
verifyEqual(testCase, imread(file), img);
info = imfinfo(file);
verifyEqual(testCase, [info.Width info.Height info.BitDepth], [1920 1080 8]);
verifyEqual(testCase, info.Compression, 'Uncompressed');
end

function test_16bit(testCase)
img = uint16(randi(1023, 600, 800)) * 64; % 10 bit camera data, saved with the full 16 bit range
file = fullfile(testCase.TestData.folder, 'a16.tif');
PIVlab_capture_write_tiff(img, file);
verifyEqual(testCase, imread(file), img);
verifyEqual(testCase, imfinfo(file).BitDepth, 16);
end

function test_sizes_after_each_other(testCase)
% the header is kept for the next image: a different size or bit depth must give a new header
sizes = [333 517; 1080 1920; 333 517; 64 2048];
for i = 1:size(sizes, 1)
    img = uint8(randi(255, sizes(i,1), sizes(i,2)));
    file = fullfile(testCase.TestData.folder, sprintf('s%d.tif', i));
    PIVlab_capture_write_tiff(img, file);
    verifyEqual(testCase, imread(file), img, sprintf('size %d x %d', sizes(i,1), sizes(i,2)));
end
img16 = uint16(randi(65535, 333, 517));
file = fullfile(testCase.TestData.folder, 's16.tif');
PIVlab_capture_write_tiff(img16, file);
verifyEqual(testCase, imread(file), img16, '16 bit after 8 bit of the same size');
end

function test_several_files_at_the_same_time(testCase)
% PIVlab_capture_write_tiffs: a block of frames on the workers of backgroundPool, 8 and 16 bit
frames = uint8(randi(255, 300, 400, 1, 12));
names = cell(1, 12);
for i = 1:12
    names{i} = fullfile(testCase.TestData.folder, sprintf('block_%02d.tif', i));
end
PIVlab_capture_write_tiffs(frames, names);
for i = 1:12
    verifyEqual(testCase, imread(names{i}), frames(:,:,1,i), sprintf('frame %d', i));
end
frames16 = uint16(randi(65535, 200, 100, 1, 4));
PIVlab_capture_write_tiffs(frames16, names(1:4));
for i = 1:4
    verifyEqual(testCase, imread(names{i}), frames16(:,:,1,i), sprintf('16 bit frame %d', i));
end
end

function test_frame_numbers_and_multiplier(testCase)
% only some frames of the block (frame numbers), multiplied (10 bit data -> full 16 bit range)
frames = uint16(randi(1023, 100, 120, 1, 10));
names = cell(1, 3);
for i = 1:3
    names{i} = fullfile(testCase.TestData.folder, sprintf('sel_%d.tif', i));
end
PIVlab_capture_write_tiffs(frames, names, 64, [2 7 9]);
verifyEqual(testCase, imread(names{1}), frames(:,:,1,2)*64);
verifyEqual(testCase, imread(names{2}), frames(:,:,1,7)*64);
verifyEqual(testCase, imread(names{3}), frames(:,:,1,9)*64);
end

function test_in_the_background(testCase)
% jobs = PIVlab_capture_write_tiffs(...) returns at once; PIVlab_capture_write_tiffs_wait waits; the frames may
% be changed meanwhile (the workers keep their own copy)
frames = uint8(randi(255, 200, 300, 1, 6));
original = frames;
names = cell(1, 6);
for i = 1:6
    names{i} = fullfile(testCase.TestData.folder, sprintf('bg_%d.tif', i));
end
jobs = PIVlab_capture_write_tiffs(frames, names);
frames(:) = 0; %#ok<NASGU> the next block from the camera buffer
PIVlab_capture_write_tiffs_wait(jobs);
for i = 1:6
    verifyEqual(testCase, imread(names{i}), original(:,:,1,i), sprintf('frame %d', i));
end
PIVlab_capture_write_tiffs_wait([]); % nothing to wait for
end

function test_image_pairs(testCase)
% PIVlab_capture_write_pairs: A = frame a, B = frame a+1, names PIVlab_####_A/B.tif from the first pair number;
% two blocks after each other (the second waits for the first)
frames = uint16(randi(1023, 50, 60, 1, 9));
folder = fullfile(testCase.TestData.folder, 'pairs');
mkdir(folder);
jobs = PIVlab_capture_write_pairs(frames, folder, 0, [2 4], 64, []);
jobs = PIVlab_capture_write_pairs(frames, folder, 2, [6 8], 64, jobs);
PIVlab_capture_write_tiffs_wait(jobs);
a_frames = [2 4 6 8];
for pair = 0:3
    a = a_frames(pair+1);
    name = fullfile(folder, sprintf('PIVlab_%04d', pair));
    verifyEqual(testCase, imread([name '_A.tif']), frames(:,:,1,a)*64, sprintf('pair %d A', pair));
    verifyEqual(testCase, imread([name '_B.tif']), frames(:,:,1,a+1)*64, sprintf('pair %d B', pair));
end
verifyEqual(testCase, numel(dir(fullfile(folder, '*.tif'))), 8);
end

function test_same_as_imwrite(testCase)
img = uint8(randi(255, 200, 300));
a = fullfile(testCase.TestData.folder, 'w.tif');
b = fullfile(testCase.TestData.folder, 'i.tif');
PIVlab_capture_write_tiff(img, a);
imwrite(img, b, 'compression', 'none');
verifyEqual(testCase, imread(a), imread(b));
end
