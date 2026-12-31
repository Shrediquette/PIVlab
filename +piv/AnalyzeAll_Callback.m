function AnalyzeAll_Callback(~, ~, ~)
if stereo.redirect('analyze_all') % stereo-PIV: both cameras, then U, V, W (stereo.per_camera)
	return
end
handles=gui.gethand;
names=piv.algorithm_names;
if names(get(handles.algorithm_selection,'value'))=="ensemble"
	piv.ensemble_piv_analyze_all
else
	piv.DCC_and_DFT_analyze_all
end
