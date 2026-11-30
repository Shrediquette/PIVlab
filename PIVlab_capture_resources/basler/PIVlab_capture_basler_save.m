function [OutputError] = PIVlab_capture_basler_save(basler_vid,nr_of_images,ImagePath,frame_nr_display)

hgui=getappdata(0,'hgui');

OutputError=0;

basler_frames_to_capture = nr_of_images*2;

if getappdata(hgui,'cancel_capture') ~=1 %capture was not cancelled --> save images from RAM to disk
	%Blocks of 50 image pairs are taken from RAM; each block is written in the background while the next one
	%is taken (PIVlab_capture_write_pairs). Abort stops between two blocks.
	n_pairs=floor(basler_frames_to_capture/2);
	block=PIVlab_capture_save_block_frames/2; %image pairs
	jobs=[];
	for first_pair=0:block:n_pairs-1
		if getappdata(hgui,'cancel_capture') == 1 %Abort pressed while saving
			message = ['Saving aborted: ' int2str(first_pair) ' of ' int2str(n_pairs) ' image pairs were saved.'];
			disp(message)
			set(frame_nr_display,'String',message);
			flushdata(basler_vid); %free the RAM of the frames that were not saved
			break
		end
		pairs_in_block=min(block,n_pairs-first_pair);
		basler_data = getdata(basler_vid,2*pairs_in_block);
		jobs = PIVlab_capture_write_pairs(basler_data,ImagePath,first_pair,1:2:2*pairs_in_block,1,jobs);
		set(frame_nr_display,'String',['Saving images to disk: Image pair ' num2str(first_pair+pairs_in_block) ' of ' num2str(n_pairs)]);
		drawnow limitrate;
	end
	PIVlab_capture_write_tiffs_wait(jobs); %the last block
end