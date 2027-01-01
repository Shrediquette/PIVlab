function configurations = capture_configurations
%All entries of the menu "Select configuration" (synchronizer / laser + camera), in the order of the menu.
%   text    shown in the menu and written into the acquisition log. It can be changed at any time: nothing in
%           PIVlab depends on it.
%   name    fixed name, stored in sessions and with the last acquisition settings. Never change it.
%   laser   'diode' (PIVlab LD-PS), 'NdYAG' (SimpleSync + Nd:YAG) or 'none'
%   camera  the camera_type. 'OPTOcam_detect': one of the OPTOcam types, the connected model is detected in
%           select_capture_config_Callback.
%A new camera also needs its settings in select_capture_config_Callback, camera_bits, camera_blind_time and
%piv_capture_Callback.
configurations = struct('text', {}, 'name', {}, 'laser', {}, 'camera', {});
%configurations(end+1) = entry('Nd:YAG (SimpleSync) + pco.pixelfly usb', 'ndyag_pco_pixelfly', 'NdYAG', 'pco_pixelfly');
%configurations(end+1) = entry('Nd:YAG (SimpleSync) + pco.panda 26 DS',  'ndyag_pco_panda',    'NdYAG', 'pco_panda');
configurations(end+1) = entry('Webcam demo (no synchronizer)',         'webcam',             'none',  'webcam');
configurations(end+1) = entry('PIVlab LD-PS + OPTOcam',                'diode_optocam',      'diode', 'OPTOcam_detect');
configurations(end+1) = entry('PIVlab LD-PS + pco.edge 26 DS CLHS',    'diode_pco_edge26',   'diode', 'pco_edge26');
configurations(end+1) = entry('PIVlab LD-PS + pco.panda 26 DS',        'diode_pco_panda',    'diode', 'pco_panda');
configurations(end+1) = entry('PIVlab LD-PS + pco.pixelfly usb',       'diode_pco_pixelfly', 'diode', 'pco_pixelfly');
configurations(end+1) = entry('PIVlab LD-PS + OPTRONIS Cyclone',       'diode_optronis',     'diode', 'OPTRONIS');
configurations(end+1) = entry('PIVlab LD-PS + Chronos',                'diode_chronos',      'diode', 'chronos');
configurations(end+1) = entry('PIVlab LD-PS + Basler acA2000-165um',   'diode_basler',       'diode', 'basler');
configurations(end+1) = entry('PIVlab LD-PS + FLIR FFY-U3-16S2M',      'diode_flir',         'diode', 'flir');

function one = entry(text, name, laser, camera)
one = struct('text', text, 'name', name, 'laser', laser, 'camera', camera);
