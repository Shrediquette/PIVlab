function Q = turbulence_quantities(stereo_mode, velocity_unit)
%TURBULENCE_QUANTITIES The turbulence statistics that PIVlab offers, in the order of the lists.
%   Q = plot.turbulence_quantities(stereo_mode, velocity_unit)
%   stereo_mode    true: also the quantities with the out-of-plane component w
%   velocity_unit  e.g. 'm/s' (default 'px/frame')
%
%   Q(k).id     number of the quantity: Display parameter of plot.derivative_calc, row id-1 of the
%               derived maps
%   Q(k).name   name in the command-line API and in exported files
%   Q(k).text   text without the unit
%   Q(k).unit   unit text
%   Q(k).label  text with the unit, for lists and the colour bar
%   The only list of these quantities: used by the panel, the extractions, the exports and the API.
%   Calculated by plot.turbulence_map.
if nargin < 2
    velocity_unit = 'px/frame';
end
squared = ['(' velocity_unit ')^2'];
%      id  name                    text                                 unit           needs w
all = {15, 'tke',                  'TKE (turbulent kinetic energy)',    squared,       false
       16, 'turbulence_intensity', 'Turbulence intensity',              '%',           false
       17, 'reynolds_uv',          'Reynolds shear stress u''v''',      squared,       false
       18, 'reynolds_uw',          'Reynolds shear stress u''w''',      squared,       true
       19, 'reynolds_vw',          'Reynolds shear stress v''w''',      squared,       true
       20, 'stdev_u',              'STDEV of u',                        velocity_unit, false
       21, 'stdev_v',              'STDEV of v',                        velocity_unit, false
       22, 'stdev_w',              'STDEV of w',                        velocity_unit, true};
Q = struct('id', {}, 'name', {}, 'text', {}, 'unit', {}, 'label', {});
for k = 1:size(all, 1)
    if stereo_mode || ~all{k, 5}
        Q(end+1).id = all{k, 1}; %#ok<AGROW>
        Q(end).name = all{k, 2};
        Q(end).text = all{k, 3};
        Q(end).unit = all{k, 4};
        Q(end).label = [all{k, 3} ' in ' all{k, 4}];
    end
end
end
