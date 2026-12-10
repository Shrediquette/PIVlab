function hint = PIVlab_capture_OPTRONIS_bitflow_stereo_hint
%PIVlab_capture_OPTRONIS_bitflow_stereo_hint  Cabling and frame grabber setup for two Cyclones on one BitFlow grabber
%(messages of PIVlab_capture_OPTRONIS_bitflow_open and acquisition.stereo_Callback). PIVlab does not read the
%registry: the setup (BitFlow_stereo_setup.bat in this folder) is described on the camera page.
hint = ['Two Cyclones on one BitFlow grabber: camera 1 (lanes 1 and 2) on grabber links 1 and 2, camera 2 on grabber links 3 and 4. ' ...
    'A possible reason: the frame grabber is not yet set up for two cameras (once per computer). See "Two cameras for stereo-PIV" on ' ...
    'https://www.pivlab.de/wiki/cameras/optronis-cyclone/'];
end
