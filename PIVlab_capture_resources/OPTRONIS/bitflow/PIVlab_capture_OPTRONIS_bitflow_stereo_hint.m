function hint = PIVlab_capture_OPTRONIS_bitflow_stereo_hint
%PIVlab_capture_OPTRONIS_bitflow_stereo_hint  Cabling and BitFlow SysReg setup for two Cyclones on one grabber
%(messages of PIVlab_capture_OPTRONIS_bitflow_open and acquisition.stereo_Callback).
hint = ['Two Cyclones on one BitFlow grabber: camera 1 (lanes 1 and 2) on grabber links 1 and 2, camera 2 on grabber links 3 and 4. ' ...
    'In BitFlow SysReg, the camera file of VFG0 and VFG2 must be Optronis-Cyclone-2-2000-M-2links_OLT.bfml.'];
end
