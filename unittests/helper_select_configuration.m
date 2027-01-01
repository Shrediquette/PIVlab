function helper_select_configuration(name)
%HELPER_SELECT_CONFIGURATION Selects an entry of the menu "Select configuration" by its fixed name
%   (acquisition.capture_configurations), e.g. 'diode_optocam'. The callback of the menu does not run.
handles = gui.gethand;
configurations = acquisition.capture_configurations;
set(handles.ac_config, 'Value', find(strcmp({configurations.name}, name)));
end
