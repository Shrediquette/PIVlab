function always_processor_Callback(hObject, ~, ~)
% Preference "Never use the graphics card"
gui.set_preference('always_processor', get(hObject, 'Value'));
end
