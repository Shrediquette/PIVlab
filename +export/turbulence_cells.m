function S=turbulence_cells(frames, velocity_unit)
%Turbulence statistics for the MAT file and workspace exports: one field per quantity (tke, reynolds_uv,
%...), a column with one cell per frame of frames, empty for frames without turbulence statistics.
S=struct();
names=plot.turbulence_quantities(isequal(gui.retr('stereomode'),1), velocity_unit);
for k=1:numel(names)
	S.(names(k).name)=cell(numel(frames),1);
end
for i=1:numel(frames)
	Q=export.turbulence_maps(frames(i), velocity_unit);
	for k=1:numel(Q)
		S.(Q(k).name){i}=Q(k).map;
	end
end
end
