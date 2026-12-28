function snapshot_message(ax)
%SNAPSHOT_MESSAGE Shows "SNAPSHOT" in the middle of the camera image for a moment (the box blinks once).
%   acquisition.snapshot_message(ax)
message = plot.overlay_text(ax, 'captureinfo', 'SNAPSHOT', 'centre', 'large');
for brightness = [0 1 0]
    if isvalid(message) % the image can be cleared during the pause (Stop button)
        set(message, 'BackgroundColor', [brightness brightness brightness 0.6], 'Color', 1 - [brightness brightness brightness]);
    end
    pause(0.05)
end
delete(message)
end
