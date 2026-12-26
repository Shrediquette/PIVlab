function AnalyzeAll_Callback(~, ~, ~)
if stereo.redirect('analyze_all') % stereo-PIV: both cameras, then U, V, W (stereo.per_camera)
	return
end
handles=gui.gethand;
if get(handles.algorithm_selection,'value')==1 || get(handles.algorithm_selection,'value')==3 || get(handles.algorithm_selection,'value')==5
	piv.DCC_and_DFT_analyze_all
end
if get(handles.algorithm_selection,'value')==2
	piv.ensemble_piv_analyze_all
end
if get(handles.algorithm_selection,'value')==4 %optical flow
	piv.wOFV_analyze_all
end
