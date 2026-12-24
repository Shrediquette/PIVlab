function Q=turbulence_maps(frame, velocity_unit)
%Turbulence statistics of one frame for the exports: the struct array of plot.turbulence_quantities with
%the maps in Q(k).map. Empty (no elements) if the frame has no turbulence statistics.
Q=plot.turbulence_quantities(isequal(gui.retr('stereomode'),1), velocity_unit);
if ~ismember(frame,plot.turbulence_frames)
	Q=Q([]);
	return
end
for k=1:numel(Q)
	Q(k).map=plot.turbulence_map_of_frame(frame, Q(k).id);
end
end
