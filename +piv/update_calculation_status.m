function update_calculation_status(~, ~)
% Text in the PIV settings panel: Rust or MATLAB version, processor or graphics card?
handles = gui.gethand;
[~, text] = piv.settings_from_gui(handles);
set(handles.calculation_status, 'String', text);
end
