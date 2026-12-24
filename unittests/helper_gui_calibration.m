function helper_gui_calibration(c, sz)
%HELPER_GUI_CALIBRATION Apply the calibration of a truth case (helper_truth_cases) in the PIVlab window,
%   with its calibration controls and without dialogs. sz: [height width] of the images.
h = gui.gethand;
set(h.x_axis_direction, 'Value', c.xdir);
set(h.y_axis_direction, 'Value', c.ydir);
data = struct('pointscali', [], 'points_offsetx', [], 'points_offsety', [], 'size_of_the_image', sz);
switch c.kind
    case 'px'
        set(h.realdist, 'String', '1');
        set(h.time_inp, 'String', '1');
    case 'ref'
        data.pointscali = [0 0; c.ref(1) 0];
        set(h.realdist, 'String', num2str(c.ref(2) * 1000, 12));
        set(h.time_inp, 'String', num2str(c.dt * 1000, 12));
    otherwise
        data.pointscali = [0 0; c.px_per_m * 0.1 0];   % 100 mm
        set(h.realdist, 'String', '100');
        set(h.time_inp, 'String', num2str(c.dt * 1000, 12));
end
if ~isempty(c.origin)
    data.points_offsetx = [c.origin 0];   % this pixel has x = 0 mm
    data.points_offsety = [c.origin 0];   % and y = 0 mm
end
calibrate.apply_calibration_data(data);
extract.update_choice_lists(h);   % extraction lists with the units (filled when the panel opens)
gui.put('derived', []);
end
