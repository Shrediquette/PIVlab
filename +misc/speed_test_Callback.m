function speed_test_Callback(~, ~, ~)
% Button in the preferences
gui.toolsavailable(0, 'Speed test...')
try
    misc.speed_test;
catch err
    disp(err.message)
end
gui.toolsavailable(1)
end
