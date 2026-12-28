function realtime_piv_Callback(box, ~, ~)
%REALTIME_PIV_CALLBACK "Displacement": live displacement in the PIV preview (acquisition.realtime_piv).
%The capture loop reads realtime_piv_enabled, not the checkbox.
if box.Value == 1
    [supported, reason] = acquisition.realtime_supported;
    if ~supported
        box.Value = 0;
        gui.custom_msgbox('msg', getappdata(0, 'hgui'), 'Displacement', reason, 'modal');
    end
end
gui.put('realtime_piv_enabled', box.Value);
end
