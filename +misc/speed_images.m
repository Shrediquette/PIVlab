function src = speed_images(folder, image_size)
%SPEED_IMAGES Four artificial image pairs for misc.speed_test.
%   src = misc.speed_images(folder, image_size)   struct for import.read_frame, the images are in folder
files = cell(1, 8);
for i = 1:4
    A = rand(image_size);
    A(A < 0.99) = 0;
    A = imgaussfilt(A, 1);
    A = uint8(A / max(A(:)) * 255);
    files{2*i - 1} = fullfile(folder, sprintf('%d_%d_A.tif', image_size(1), i));
    files{2*i} = fullfile(folder, sprintf('%d_%d_B.tif', image_size(1), i));
    imwrite(A, files{2*i - 1})
    imwrite(circshift(A, [2 5]), files{2*i})
end
imgs = pivlab.readImages(string(files), "pairwise");
src = struct('filepath', {imgs.filepath}, 'framenum', imgs.framenum, 'framepart', imgs.framepart, ...
    'cam', {imgs.cam}, 'background', {imgs.background}, 'image_size', image_size);
end
