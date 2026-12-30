function AnalyzeAll_Callback(~, ~, ~)
if stereo.redirect('analyze_all') % stereo-PIV: both cameras, then U, V, W (stereo.per_camera)
	return
end
handles=gui.gethand;
if ismember(get(handles.algorithm_selection,'value'), [1 3 5 6 7]) %FFT, DCC, least squares matching (MATLAB, Rust), FFT (Rust)
	piv.DCC_and_DFT_analyze_all
end
if get(handles.algorithm_selection,'value')==2
	piv.ensemble_piv_analyze_all
end
if get(handles.algorithm_selection,'value')==4 %optical flow
	piv.wOFV_analyze_all
end
