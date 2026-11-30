function settings = remove_always_unticked(settings)
% Removes the checkboxes that always start unticked from settings (struct of gui.collect_settings):
% the live overlays Sharpness, Grid, Calibration, Displacement and Save of the image acquisition.
% gui.apply_settings then gives them their default value (unticked). Used at the start
% (gui.apply_last_acquisition_settings) and when a session is loaded (import.load_session_Callback).
always_unticked = {'ac_displ_sharp', 'ac_displ_grid', 'calib_dolivedetect', 'ac_realtime_PIV', 'ac_pivcapture_save'};
if ~isfield(settings, 'acquisition') || ~isstruct(settings.acquisition)
    return
end
for k = 1:numel(always_unticked)
    if isfield(settings.acquisition, always_unticked{k})
        settings.acquisition = rmfield(settings.acquisition, always_unticked{k});
    end
end
end
