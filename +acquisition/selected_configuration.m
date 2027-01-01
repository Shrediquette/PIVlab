function configuration = selected_configuration
%The selected entry of the menu "Select configuration": struct with text, name, laser and camera
%(see acquisition.capture_configurations, the menu is made from the same list).
handles = gui.gethand;
configurations = acquisition.capture_configurations;
configuration = configurations(get(handles.ac_config,'Value'));
