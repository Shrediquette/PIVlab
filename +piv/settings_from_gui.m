function [s, status] = settings_from_gui(handles)
%SETTINGS_FROM_GUI Collect the pre-processing and PIV settings from the PIVlab GUI controls.
%   s = piv.settings_from_gui(handles) returns the settings struct used by piv.analyze_pair.
%   [s, status] = ... also returns the text about version and graphics card, see piv.calculation_status.
if nargin < 1
    handles=gui.gethand;
end
algorithms = piv.algorithm_names;
s.algorithm = char(algorithms(get(handles.algorithm_selection,'Value')));
% pre-processing
s.clahe=get(handles.clahe_enable,'value');
s.clahesize=str2double(get(handles.clahe_size, 'string'));
s.highp=get(handles.highpass_enable,'value');
s.highpsize=str2double(get(handles.highpass_size, 'string'));
s.intenscap=get(handles.intenscap_enable, 'value');
s.wienerwurst=get(handles.wiener_enable, 'value');
s.wienerwurstsize=str2double(get(handles.wiener_size, 'string'));
s.autolimit=get(handles.autolimit_enable, 'value');
s.minintens=str2double(get(handles.minintens, 'string'));
s.maxintens=str2double(get(handles.maxintens, 'string'));
s.roirect=gui.retr('roirect');
% PIV
s.interrogationarea=str2double(get(handles.pass1_size, 'string'));
s.step=str2double(get(handles.pass1_step, 'string'));
s.subpixfinder=get(handles.subpixel_estimator,'value');
s.passes=1;
if get(handles.pass2_enable,'value')==1
    s.passes=2;
end
if get(handles.pass3_enable,'value')==1
    s.passes=3;
end
if get(handles.pass4_enable,'value')==1
    s.passes=4;
end
s.int2=str2num(get(handles.pass2_size,'string')); %#ok<ST2NM>
s.int3=str2num(get(handles.pass3_size,'string')); %#ok<ST2NM>
s.int4=str2num(get(handles.pass4_size,'string')); %#ok<ST2NM>
s.mask_auto = get(handles.disable_autocorrelation,'value');
s.corr_quality = get(handles.correlation_robustness,'Value');
[s.imdeform, s.repeat, s.do_pad] = piv.corr_quality_params(s.corr_quality);
s.repeat_last_pass = 0; % only on the command line (pivlab.analyze, RepeatLastPass)
s.delta_diff_min = 0;
s.compute_uncertainty = get(handles.uncertainty_enable,'Value');
s.do_correlation_matrices = 0;
% optical flow
s.ofv.smoothness = str2double(get(handles.ofv_eta,'String'));
levels = get(handles.ofv_pyramid_levels,'String');
s.ofv.levels = str2double(levels{get(handles.ofv_pyramid_levels,'Value')});
filters = [0 3 5 9]; % off, 3x3, 5x5, 9x9
s.ofv.median = filters(get(handles.ofv_median,'Value'));
patches = {[], 128, 256, 512, 1024, []}; % off, 128 ... 1024, default
s.ofv.patch_size = patches{get(handles.ofv_parallelpatches,'Value')};
s.ofv.parallel = double(get(handles.ofv_parallelpatches,'Value') > 1);
s.ofv.show_progress = 0;
s.use_rust = 1;
[use_gpu, status] = piv.calculation_status(s, gui.retr('expected_image_size'));
s.use_gpu = double(use_gpu);
end
