function set_preference(name, value)
% Stores a per-user preference of PIVlab (see gui.get_preference).
if isappdata(0, 'PIVlab_test_preferences') % unit tests: only in the memory, see helper_setup_once
    stored = getappdata(0, 'PIVlab_test_preferences');
    stored.(name) = value;
    setappdata(0, 'PIVlab_test_preferences', stored);
    return
end
try
    setpref('PIVlab', name, value);
catch err
    disp(['-> Could not store the preference ' name ': ' err.message])
end
end
