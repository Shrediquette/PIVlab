function remove_result_frames(frames)
%REMOVE_RESULT_FRAMES Remove frames made by temporal operations (mean, sum, turbulence statistics).
%   plot.remove_result_frames           all of them
%   plot.remove_result_frames(frames)   frames: numbers of the frames in the frame slider
% Removes them from every list that has one entry (or two: image A and B) per frame, so that a frame
% that is appended later does not get e.g. the colour map of a removed one. Real image pairs
% (ismean = 0) are never removed. Does not update the display.
ismean=gui.retr('ismean');
ismean=ismean(:);
if nargin<1
	frames=1:numel(ismean);
end
frames=unique(frames(:).');
frames=frames(frames<=numel(ismean));
frames=frames(ismean(frames)==1);
if isempty(frames)
	return
end
images=sort([2*frames-1, 2*frames]);

%two entries per frame. framenum / framepart belong to image files, video_frame_selection to videos
lists={'filepath','filename','framenum','framepart'};
if isequal(gui.retr('video_selection_done'),1)
	lists={'filepath','filename','video_frame_selection'};
end
for k=1:numel(lists)
	list=gui.retr(lists{k});
	list(images(images<=size(list,1)),:)=[];
	gui.put(lists{k},list);
end
%one entry per frame: a column of the results, a cell of the deleted vectors and of the masks
lists={'resultslist','derived','manualdeletion'};
for k=1:numel(lists)
	list=gui.retr(lists{k});
	list(:,frames(frames<=size(list,2)))=[];
	gui.put(lists{k},list);
end
masks_in_frame=gui.retr('masks_in_frame');
if iscell(masks_in_frame)
	masks_in_frame(frames(frames<=numel(masks_in_frame)))=[];
	gui.put('masks_in_frame',masks_in_frame);
end
ismean(frames)=[];
gui.put('ismean',ismean);
stereo.sync_mean_frames %stereo-PIV: remove them from the other camera too
end
