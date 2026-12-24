function out = turbulence_map(C, mean_velocity, id, cal, reference)
%TURBULENCE_MAP One map of the turbulence statistics in the user's units (no GUI needed).
%   out = plot.turbulence_map(C, mean_velocity, id, cal, reference)
%   C              covariances in px^2 / frame^2 (plot.turbulence_covariances)
%   mean_velocity  struct with the mean displacements u, v and (stereo-PIV) w in px per frame; w can be []
%   id             plot.turbulence_quantities: 15 = TKE, 16 = turbulence intensity in %,
%                  17 / 18 / 19 = Reynolds shear stress u'v' / u'w' / v'w',
%                  20 / 21 / 22 = standard deviation of u / v / w
%   cal            struct with calu, calv
%   reference      reference velocity of the turbulence intensity in the user's units; [], NaN or 0:
%                  the magnitude of the local mean velocity
%   out            the map, [] if C has no w component but the quantity needs it
%
%   The velocities are along the axes of the user (x, y, z right-handed), so a Reynolds shear stress
%   changes its sign when one of its axes is reversed. It is the mean of u'v', without the minus sign
%   and the density.
calu = cal.calu;
calv = cal.calv;
calw = calibrate.w_factor(calu, calv); % w is positive along z = x cross y
has_w = isfield(C, 'ww');
out = [];
if ismember(id, [18 19 22]) && ~has_w
    return
end
switch id
    case {15, 16}
        out = 0.5 * (C.uu * calu^2 + C.vv * calv^2);
        components = 2;
        if has_w
            out = out + 0.5 * C.ww * calw^2;
            components = 3;
        end
        if id == 16
            % root mean square of the measured components, relative to the reference velocity
            if isempty(reference) || isnan(reference) || reference == 0
                reference = (mean_velocity.u * calu).^2 + (mean_velocity.v * calv).^2;
                if has_w
                    reference = reference + (mean_velocity.w * calw).^2;
                end
                reference = sqrt(double(reference));
                reference(reference == 0) = NaN;
            end
            out = 100 * sqrt(2 * out / components) ./ abs(reference);
        end
    case 17
        out = C.uv * calu * calv;
    case 18
        out = C.uw * calu * calw;
    case 19
        out = C.vw * calv * calw;
    case 20
        out = sqrt(C.uu) * abs(calu);
    case 21
        out = sqrt(C.vv) * abs(calv);
    case 22
        out = sqrt(C.ww) * abs(calw);
    otherwise
        error('plot:turbulence_map:id', 'Unknown turbulence quantity %d.', id);
end
end
