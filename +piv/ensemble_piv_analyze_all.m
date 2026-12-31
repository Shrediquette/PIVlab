function ensemble_piv_analyze_all
handles=gui.gethand;
try
	if get(handles.update_display_checkbox,'Value')==1
		gui.put('update_display',1);
	else
		gui.put('update_display',0);
		%text(50,50,'Please wait...','color','r','fontsize',14, 'BackgroundColor', 'k','tag','hint');
	end
catch
	gui.put('update_display',1)
end
gui.put('cancel',0);
ok=gui.checksettings;
if ok==1
	plot.remove_result_frames %frames with temporal statistics belong to the old results
	gui.put('ismean',[]);
	gui.put('derived',[]);
	filepath=gui.retr('filepath');
	framenum=gui.retr('framenum');
	framepart=gui.retr('framepart');
	filename=gui.retr('filename');
	resultslist=cell(0); %clear old results
	gui.toolsavailable(0,'Ensemble analysis of all frames...');
	set (handles.cancelbutt, 'enable', 'on');
	gui.sliderrange(1)
	preproc.Autolimit_Callback %before the settings are read: it updates the intensity limits
	inputs=piv.ensemble_inputs(piv.settings_from_gui(handles));
	bg_img_A = gui.retr('bg_img_A'); %contains bg image, or is empty array
	bg_img_B = gui.retr('bg_img_B');
	%übergeben: Video frame selection

	%ensemble correlation ist anders... Hier müsste für alle frames bereits eine pixelmaske berechnet und übergeben werden.
	[tmp,~]=import.get_img(1);

	masks_in_frame=gui.retr('masks_in_frame');
	if isempty(masks_in_frame)
		%masks_in_frame=cell(floor(size(filepath,1)/2),1);
		masks_in_frame=cell(1,floor(size(filepath,1)/2));
	end
	converted_mask=cell(floor(size(filepath,1)/2),1);
	for ii=1:floor(size(filepath,1)/2)
		if numel(masks_in_frame) < ii
			masks_in_frame{ii}=cell(0);
		end
		mask_positions=masks_in_frame{ii};
		if ~isempty(mask_positions) %empty: no mask
			converted_mask{ii}=mask.convert_masks_to_binary(size(tmp(:,:,1)),mask_positions);
		end
	end

	video_frame_selection=[];
	if gui.retr('video_selection_done') == 1
		video_frame_selection=gui.retr('video_frame_selection');
		filepath=gui.retr('video_reader_object');
	end
	try
		[x, y, u, v, typevector,correlation_map] = piv.piv_FFTensemble(inputs{:}, ...
			'filepath', filepath, 'framenum', framenum, 'framepart', framepart, 'video_frame_selection', video_frame_selection, ...
			'bg_img_A', bg_img_A, 'bg_img_B', bg_img_B, 'converted_mask', converted_mask);
	catch problem %same as cancel, otherwise the window would stay locked
		gui.put('cancel',1);
		gui.custom_msgbox('error',getappdata(0,'hgui'),'Error',problem.message,'modal');
	end

	cancel = gui.retr('cancel');
	if isempty(cancel)==1 || cancel ~=1
		%Fill all frames with the same result
		%{
        for filler=1:size(filepath,1)/2
            resultslist{1,filler}=x;
            resultslist{2,filler}=y;
            resultslist{3,filler}=u;
            resultslist{4,filler}=v;
            resultslist{5,filler}=typevector;
            resultslist{6,filler}=[];
        end
		%}

		%fill only first frame with results
		resultslist{1,1}=x;
		resultslist{2,1}=y;
		resultslist{3,1}=u;
		resultslist{4,1}=v;
		resultslist{5,1}=typevector;
		resultslist{6,1}=[];
		resultslist{12,1}=correlation_map;

		gui.put('resultslist',resultslist);
		set(handles.fileselector, 'value', 1);
		set(handles.progress, 'string' , ['Frame progress: 100%'])
		%set(handles.overall, 'string' , ['Total progress: ' int2str((i+1)/2/(size(filepath,1)/2)*100) '%'])
		gui.update_progress(0)
		gui.put('subtr_u', 0);
		gui.put('subtr_v', 0);
		gui.sliderdisp(gui.retr('pivlab_axis'))
		%delete(findobj('tag', 'annoyingthing'));
		set(handles.overall, 'string' , ['Total progress: ' int2str(100) '%'])
		set(handles.totaltime, 'String',['Analysis time: ' num2str(round(toc*10)/10) ' s']);
		try
			sound(audioread(fullfile('+misc','finished.mp3')),44100);
		catch
		end
	else %user pressed cancel, no results
		if verLessThan('matlab','8.4')
			delete (findobj(gui.retr('pivlab_axis'),'type', 'hggroup'))
		else
			delete (findobj(gui.retr('pivlab_axis'),'type', 'quiver'))
		end
		%magnitude-colored vectors are line objects, not quivers
		delete (findobj(gui.retr('pivlab_axis'),'Tag', 'pivlab_vector'))
		%delete(findobj('tag', 'annoyingthing'));
		set(handles.overall, 'string' , ['Total progress: ' int2str(100) '%'])
		set(handles.totaltime, 'String','Time left: N/A');
		set(handles.progress, 'string' , ['Frame progress: 100%'])
		gui.update_progress(0)
		gui.sliderdisp(gui.retr('pivlab_axis'))
	end

	gui.put('cancel',0);
	gui.toolsavailable(1);
end

