function units=unit_texts(calu, calxy, displacement_only)
%Unit texts of the exported data: units.length (x, y), units.velocity (u, v, w, magnitude),
%units.time (derivatives).
if (calu==1 || calu==-1) && calxy==1 %not calibrated
	units.length='px';
	units.velocity='px/frame';
	units.time='frame';
elseif ~isempty(displacement_only) && displacement_only == 1
	units.length='m';
	units.velocity='m/frame';
	units.time='frame';
else
	units.length='m';
	units.velocity='m/s';
	units.time='s';
end
