function center_on_main_window(fig)
%CENTER_ON_MAIN_WINDOW Move a dialog to the centre of the PIVlab main window (on its monitor)
hgui = getappdata(0, 'hgui');
fig_pos = get(fig, 'Position');
if isempty(hgui) || ~isgraphics(hgui)
    movegui(fig, 'center')
    return
end
main_pos = getpixelposition(hgui);
pos = round(main_pos(1:2) + main_pos(3:4) / 2 - fig_pos(3:4) / 2);
monitors = get(0, 'MonitorPositions');
mon = monitors(1, :);
centre = main_pos(1:2) + main_pos(3:4) / 2;
for i = 1:size(monitors, 1)
    m = monitors(i, :);
    if centre(1) >= m(1) && centre(1) < m(1) + m(3) && centre(2) >= m(2) && centre(2) < m(2) + m(4)
        mon = m;
    end
end
pos(1) = min(max(pos(1), mon(1)), mon(1) + mon(3) - fig_pos(3));
pos(2) = min(max(pos(2), mon(2)), mon(2) + mon(4) - fig_pos(4) - 30);
set(fig, 'Position', [pos fig_pos(3:4)])
end
