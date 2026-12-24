function text=turbulence_explanation(velocity_unit)
%Explanation of the turbulence statistics in the MAT file and workspace exports, with their units.
Q=plot.turbulence_quantities(isequal(gui.retr('stereomode'),1), velocity_unit);
parts=cell(1,numel(Q));
for k=1:numel(Q)
	parts{k}=[Q(k).name ' = ' Q(k).label];
end
text=['Turbulence statistics (frames made with "Turbulence statistics", the velocities of these frames are the mean): ' strjoin(parts,', ') '.'];
end
