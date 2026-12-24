function ok = temporal_operation(operation, selection)
%TEMPORAL_OPERATION Append frames with temporal statistics to the results of the PIVlab window.
%   ok = plot.temporal_operation(operation, selection)
%   operation  'mean', 'sum' or 'turbulence' (mean velocity with the covariances of the velocity
%              fluctuations in resultslist row 18, see plot.turbulence_covariances)
%   selection  frames as text, e.g. '1:end' or '1,4,7:10'. Several rows ('[1:10:end;2:10:end]', e.g.
%              phase averages) give one frame per row. 'end' is the last frame that is no mean frame.
%   ok         true if the frames were appended. The first new frame is the first one after the
%              frames that existed before; the display is not updated.
% Uses the velocities that are displayed: smoothed if data smoothing was applied, else validated.
% Used by plot.temporal_operation_Callback and plot.turbulence_calculate_Callback.
ok=false;
filepath=gui.retr('filepath');
resultslist=gui.retr('resultslist');
if isempty(resultslist) || isempty(filepath)
	return
end
ismean=gui.retr('ismean');
ismean=ismean(:);
if isempty(ismean)
	ismean=zeros(size(resultslist,2),1);
end

%% frames
[rows, row_texts, selection_ok]=misc.parse_frame_selection(selection, find(ismean==0,1,'last'));
if ~selection_ok
	show_error('Error',['Error in frame selection syntax. Please use the following syntax (examples):' newline '1:3' newline '1,3,7,9' newline '1:3,7,8,9,11:13' newline 'For multiple averages (e.g. phase average) use rows: [1:10:end;2:10:end]']);
	return
end
used=unique([rows{:}]);
if used(1)<1 || used(end)>numel(ismean)
	show_error('Error','Your selected range exceeds the amount of analyzed frames.');
	return
end
if any(ismean(used)==1)
	show_error('Error','You must not include frames in your selection that already consist of mean vectors.');
	return
end
if used(end)>size(resultslist,2) || any(cellfun('isempty',resultslist(1,used)))
	show_error('Error','Your selected range includes non-analyzed frames.');
	return
end
for k=2:numel(used)
	if ~isequal(size(resultslist{1,used(k)}),size(resultslist{1,used(1)}))
		show_error('Averaging / summing not possible...','All analyses of one session have to be of the same size and have to be analyzed with identical PIV settings.');
		return
	end
end
if strcmp(operation,'turbulence')
	for r=1:numel(rows)
		if numel(unique(rows{r}))<2
			show_error('Error','Turbulence statistics need at least two different frames.');
			return
		end
	end
end

%% one new frame per row
filename=gui.retr('filename');
framenum=gui.retr('framenum');
framepart=gui.retr('framepart');
video_frame_selection=gui.retr('video_frame_selection');
is_video=~isequal(gui.retr('video_selection_done'),0);
masks_in_frame=gui.retr('masks_in_frame');
for r=1:numel(rows)
	frames=rows{r};
	new=size(filepath,1)/2+1;
	if ~isempty(masks_in_frame)
		masks_in_frame=common_mask(masks_in_frame, frames, new);
	end

	%statistics (shared with the command-line API: pivlab.temporal, pivlab.turbulence)
	[U, V, TV, W]=velocities(resultslist, frames);
	[u, v, typevector, w, C]=plot.temporal_stats(U, V, TV, operation, W);
	resultslist(1:2,new)=resultslist(1:2,frames(1)); %x, y
	resultslist{3,new}=u;
	resultslist{4,new}=v;
	resultslist{5,new}=typevector;
	if ~isempty(w) %stereo-PIV
		resultslist{16,new}=w;
	end
	if ~isempty(C) %turbulence statistics
		resultslist{18,new}=C;
	end
	ismean(new,1)=1;

	%image and name of the frame: the first image of the selection
	label=[upper(operation) ' of frames ' row_texts{r}];
	if numel(rows)>1
		label=[label ' #' num2str(r)]; %#ok<AGROW>
	end
	for image=2*new-1:2*new
		filepath{image,1}=filepath{2*frames(1)-1};
		filename{image,1}=label;
		if is_video
			video_frame_selection(image,1)=video_frame_selection(2*frames(1)-1);
		else
			framenum(image,1)=framenum(2*frames(1)-1,1);
			framepart(image,:)=framepart(2*frames(1)-1,:);
		end
	end
end
gui.put('masks_in_frame',masks_in_frame);
gui.put('ismean',ismean);
gui.put('resultslist',resultslist);
gui.put('filepath',filepath);
gui.put('filename',filename);
gui.put('framenum',framenum);
gui.put('framepart',framepart);
gui.put('video_frame_selection',video_frame_selection);
stereo.sync_mean_frames %stereo-PIV: the other camera gets the same mean frames
gui.sliderrange(1)
ok=true;
end

function [U, V, TV, W]=velocities(resultslist, frames)
%The displayed velocities of the frames, H x W x N (W: stereo-PIV, else [])
[~, ~, u, ~, ~, w]=plot.get_desired_u_and_v(resultslist, 2*frames(1)-1);
U=zeros([size(u) numel(frames)],'like',u);
V=U;
TV=zeros(size(U),'uint8');
W=[];
if ~isempty(w)
	W=zeros(size(U),'like',w);
end
for k=1:numel(frames)
	[~, ~, U(:,:,k), V(:,:,k), TV(:,:,k), w]=plot.get_desired_u_and_v(resultslist, 2*frames(k)-1);
	if ~isempty(W)
		W(:,:,k)=w;
	end
end
end

function masks_in_frame=common_mask(masks_in_frame, frames, new)
%The new frame gets a mask where all of its frames are masked.
masks_in_frame(new:end)=[]; %no mask of an earlier frame with this number
expected_image_size=gui.retr('expected_image_size');
expected_image_size=expected_image_size(1:2);
masked=true(expected_image_size);
previous=[];
for k=1:numel(frames)
	positions=cell(0);
	if numel(masks_in_frame)>=frames(k)
		positions=masks_in_frame{frames(k)};
	end
	if k>1 && isequal(positions,previous) %often the same mask in all frames
		continue
	end
	masked=masked & mask.convert_masks_to_binary(expected_image_size,positions);
	previous=positions;
	if ~any(masked(:))
		break
	end
end
outlines=bwboundaries(masked,'holes');
masks_in_frame=mask.px_to_rois(outlines,new,masks_in_frame,'on');
end

function show_error(title, message)
gui.custom_msgbox('error',getappdata(0,'hgui'),title,message,'modal');
end
