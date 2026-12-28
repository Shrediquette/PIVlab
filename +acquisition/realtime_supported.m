function [supported, reason] = realtime_supported
%REALTIME_SUPPORTED Can the PIV preview of the selected camera show the live displacement ("Displacement")?
%   reason: text for the user when it is not supported.
%   Needed: a camera driver that calls acquisition.realtime_piv, a first frame that is always A, and image pairs at
%   regular times (internal trigger), otherwise lost frames could not be found.
supported = false;
reason = '';
if strcmp(gui.retr('camera_type'), 'webcam') % no synchronizer: the capture loop takes A and B one after the other
    supported = true;
elseif ~any(strcmp(gui.retr('camera_type'), {'OPTOcam', 'OPTOcam_2_80_v2'}))
    reason = '"Displacement" is available for the OPTOcam 2/80 and the webcam.';
elseif acquisition.capture_cameras > 1
    reason = '"Displacement" is available with one camera only.';
elseif external_trigger
    reason = '"Displacement" needs the internal trigger of the synchronizer.';
else
    supported = true;
end
end

function external = external_trigger
% as in acquisition.control_simple_sync_serial
handles = gui.gethand;
external = get(handles.ac_enable_ext_trigger, 'Value') == 1;
if strcmpi(gui.retr('sync_type'), 'oltSync')
    external = any(strcmpi(gui.camera_setting('oltSync_triggermode'), {'activehigh', 'singlerising'}));
end
end
