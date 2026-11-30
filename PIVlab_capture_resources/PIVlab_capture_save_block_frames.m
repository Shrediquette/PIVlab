function frames = PIVlab_capture_save_block_frames()
%PIVLAB_CAPTURE_SAVE_BLOCK_FRAMES Frames per block when a recording is saved from RAM (even: A/B pairs).
%   The save functions take a block from RAM (getdata) and write it in the background while taking the next one,
%   so saving needs about two blocks of RAM in addition to the recording (PIVlab_capture_max_possible_images).
frames = 100;
