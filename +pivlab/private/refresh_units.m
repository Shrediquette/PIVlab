function res = refresh_units(res)
%REFRESH_UNITS Recompute the user-facing fields (x, y, u, v, ...) from the pixel data in res.px.
c = res.calibration;
p = res.px;
imsize = res.images.imageSize;
[res.x, res.y] = calibrate.apply_xy(p.x, p.y, c, imsize);
u = p.u; v = p.v;
if res.smoothed && ~isempty(p.u_smoothed)
    u = p.u_smoothed; v = p.v_smoothed;
end
res.u = u*c.calu;
res.v = v*c.calv;
res.u_raw = p.u_raw*c.calu;
res.v_raw = p.v_raw*c.calv;
if isfield(p, 'w') % stereo-PIV: out-of-plane component, positive along z = x cross y
    w = p.w;
    if res.smoothed && ~isempty(p.w_smoothed)
        w = p.w_smoothed;
    end
    calw = calibrate.w_factor(c.calu, c.calv);
    res.w = w*calw;
    res.w_raw = p.w_raw*calw;
end
if isempty(p.uncertainty)
    res.uncertainty = [];
else
    res.uncertainty = p.uncertainty*abs(c.calu);
end
units = export.unit_texts(c.calu, c.calxy, c.displacement_only);
res.units = string(units.velocity);
end
