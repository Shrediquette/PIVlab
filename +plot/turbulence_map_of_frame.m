function map = turbulence_map_of_frame(frame, id)
%TURBULENCE_MAP_OF_FRAME One map of the turbulence statistics (plot.turbulence_quantities) for a frame
%   of the PIVlab window, with the calibration and the reference velocity that are set now.
%   [] if the frame was not made by "Turbulence statistics" (no covariances in resultslist row 18).
map=[];
if ~ismember(frame,plot.turbulence_frames)
	return
end
resultslist=gui.retr('resultslist');
handles=gui.gethand;
mean_velocity.u=resultslist{3,frame};
mean_velocity.v=resultslist{4,frame};
mean_velocity.w=resultslist{16,frame}; %stereo-PIV, else []
cal.calu=gui.retr('calu');
cal.calv=gui.retr('calv');
reference=str2double(get(handles.turbulence_reference,'String')); %empty: NaN = local mean velocity
map=plot.turbulence_map(resultslist{18,frame},mean_velocity,id,cal,reference);
end
