function [max_possible_images] = PIVlab_capture_max_possible_images(ROI,bitmode)
%Maximum number of double images of one camera that fit into the free RAM (stereo: divide by the number of cameras).
%All save functions of cameras that record into RAM (Basler, FLIR, OPTOcam, OPTRONIS) take the frames from RAM in
%blocks (getdata removes them from the buffer) and write one block while taking the next one: saving needs about
%two blocks in addition, not a second copy of the whole recording. Grabber buffers (OPTRONIS on BitFlow: a ring of
%125 frames) are negligible.
if bitmode>8
	bitmode=16; %even if data from camera is only 10 or 12 bit, the datatype it will be stored in is uint16.
end
[~,systemview] = memory;
mem_free=systemview.PhysicalMemory.Available/1024^3;
%RAM that stays free: the Image Acquisition Toolbox refuses frames ("insufficient free physical memory") when
%about 10 % of the physical RAM is left (rig 2026-12-02: stopped at 13 GB free of 127.6 GB), at least 0.5 GB for MATLAB.
ram_reserve=max(0.5, 0.11*systemview.PhysicalMemory.Total/1024^3);
frame_GB = ROI(3)*ROI(4)*bitmode/8/1024^3;
save_frames = 2*PIVlab_capture_save_block_frames; %two blocks of the save functions
max_possible_images = max(0, floor(((mem_free-ram_reserve)/frame_GB - save_frames) / 2)); %max possible double images
