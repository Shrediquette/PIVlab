function sz = helper_gui_noise_session(folder, n_pairs)
%HELPER_GUI_NOISE_SESSION Starts PIVlab and analyses noise images: a quick way to a session with results,
%   which the truth-based tests then replace by an analytic flow (resultslist).
%   sz = helper_gui_noise_session(folder, n_pairs)
%   folder   the images (320 x 320 px, 8 bit tif) are written here
%   n_pairs  number of image pairs (frames)
%   sz       [height width] of the images. 16 px vector grid (one pass, 32 px windows)
sz = [320 320];
files = cell(2 * n_pairs, 1);
rng(7);
for k = 1:numel(files)
    files{k} = fullfile(folder, sprintf('noise_%02d.tif', k));
    imwrite(uint8(255 * rand(sz)), files{k});
end
helper_start_pivlab();
h = gui.gethand;
set(h.pass1_size, 'String', '32');
piv.intarea_Callback(h.pass1_size, [], []);
set(h.pass1_step, 'String', '16');
piv.step_Callback(h.pass1_step, [], []);
set(h.pass2_enable, 'Value', 0);
piv.pass2_checkbox_Callback(h.pass2_enable, [], []);
helper_gui_load_images(files, 1);
helper_gui_analyze();
end
