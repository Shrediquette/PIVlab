function units = unit_texts
%UNIT_TEXTS Unit texts for the calibration of the PIVlab window: units.length, units.velocity, units.time
%   (export.unit_texts).
units = export.unit_texts(gui.retr('calu'), gui.retr('calxy'), gui.retr('displacement_only'));
end
