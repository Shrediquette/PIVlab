function AnalyzeSingle_Callback(~, ~, ~)
if stereo.redirect('analyze_current') % stereo-PIV: both cameras, then U, V, W (stereo.per_camera)
	return
end
handles=gui.gethand;
ok=gui.checksettings;
if ok==1
	resultslist=gui.retr('resultslist');
	set(handles.progress, 'string' , ['Frame progress: 0%']);
	set(handles.Settings_Apply_current, 'string' , ['Please wait...']);
	gui.toolsavailable(0,'Analyzing the current frame...');drawnow;
	handles=gui.gethand;
	filepath=gui.retr('filepath');
	selected=2*floor(get(handles.fileselector, 'value'))-1;
	ismean=gui.retr('ismean');
	if size(ismean,1)>=(selected+1)/2
		if ismean((selected+1)/2,1) ==1
			currentwasmean=1;
		else
			currentwasmean=0;
		end
	else
		currentwasmean=0;
	end
	if currentwasmean==0
		tic;
		[image1,~]=import.get_img(selected);
		[image2,~]=import.get_img(selected+1);
		current_mask_nr=floor(get(handles.fileselector, 'value'));
		masks_in_frame=gui.retr('masks_in_frame');
		if isempty(masks_in_frame)
			masks_in_frame=cell(1,current_mask_nr);
		end
		if numel(masks_in_frame)<current_mask_nr
			mask_positions=cell(0);
		else
			mask_positions=masks_in_frame{current_mask_nr};
		end
		u2=[]; v2=[]; umap=[];
		%shared with the command-line API (pivlab.analyze). Ensemble: one pair = FFT
		preproc.Autolimit_Callback %updates the displayed intensity limits
		s = piv.settings_from_gui(handles);
		if strcmp(s.algorithm,'ensemble')
			s.algorithm='fft';
		end
		try
			r = piv.analyze_pair(image1, image2, mask_positions, s);
			x=r.x; y=r.y; u=r.u; v=r.v; typevector=r.typevector;
			correlation_map=r.correlation_map; u2=r.u2; v2=r.v2; umap=r.umap;
		catch ME
			disp(getReport(ME))
			%no result: stop here (the code below needs x, y, u, v)
			gui.toolsavailable(1);
			set(handles.progress, 'string' , ['Frame progress: 0%']);
			set(handles.Settings_Apply_current, 'string' , ['Analyze current frame']);
			gui.custom_msgbox('error',getappdata(0,'hgui'),'Analysis failed',{'The analysis of this frame failed:' ME.message '' 'Details are shown in the Command Window.'},'modal');
			return
		end
		gui.toolsavailable(1);
		resultslist{1,(selected+1)/2}=x;
		resultslist{2,(selected+1)/2}=y;
		resultslist{3,(selected+1)/2}=u;
		resultslist{4,(selected+1)/2}=v;
		resultslist{5,(selected+1)/2}=typevector;
		resultslist{6,(selected+1)/2}=[];
		%clear previous interpolation results
		resultslist{7, (selected+1)/2} = [];
		resultslist{8, (selected+1)/2} = [];
		resultslist{9, (selected+1)/2} = [];
		resultslist{10, (selected+1)/2} = [];
		resultslist{11, (selected+1)/2} = [];
		resultslist{12,(selected+1)/2}=correlation_map;
		resultslist{13,(selected+1)/2}=u2;
		resultslist{14,(selected+1)/2}=v2;
		resultslist{15,(selected+1)/2}=umap;
		gui.put('derived', [])
		gui.put('resultslist',resultslist);
		set(handles.progress, 'string' , ['Frame progress: 100%'])
		set(handles.overall, 'string' , ['Total progress: 100%'])
		set(handles.Settings_Apply_current, 'string' , ['Analyze current frame']);
		time1frame=toc;
		set(handles.totaltime, 'String',['Analysis time: ' num2str(round(time1frame*100)/100) ' s']);
		set(handles.messagetext, 'String','');
		gui.put('subtr_u', 0);
		gui.put('subtr_v', 0);
		%assignin('base','correlation_matrices',correlation_matrices);
		gui.sliderdisp(gui.retr('pivlab_axis'))
	else
		%result of a temporal operation (mean, sum, ...): no image pair to analyze
		gui.toolsavailable(1);
		set(handles.progress, 'string' , ['Frame progress: 0%']);
		set(handles.Settings_Apply_current, 'string' , ['Analyze current frame']);
		gui.custom_msgbox('error',getappdata(0,'hgui'),'Not possible','This frame contains the result of a temporal operation (e.g. a mean), not an image pair. Select an image pair to analyze.','modal');
	end

end
