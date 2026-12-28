classdef webcam < handle
    %WEBCAM Simulated webcam for tests: 640 x 480, colour, 30 frames per second.
    %   Left 400 columns: structure that moves by 3 px in x and 1 px in y from frame to frame. Rest: plain wall
    %   with noise. appdata 'mock_webcam' of the root: frozen = true: always the same image (no new frames),
    %   snapshots = number of images taken; dark = true: dark image, only the left 100 columns have structure.
    properties
        structure
    end
    methods
        function obj = webcam
            rng(1)
            t = zeros(480, 400);
            t(rand(480, 400) > 0.98) = 1;
            obj.structure = min(imgaussfilt(t, 1) * 3, 1) * 200 + 20;
            setappdata(0, 'mock_webcam', struct('frozen', false, 'dark', false, 'snapshots', 0));
        end
        function I = snapshot(obj)
            pause(1/30)
            S = getappdata(0, 'mock_webcam');
            if ~S.frozen
                S.snapshots = S.snapshots + 1;
                setappdata(0, 'mock_webcam', S);
            end
            rng(S.snapshots)
            grey = 120 * ones(480, 640);
            grey(:, 1:400) = circshift(obj.structure, S.snapshots * [1 3]);
            grey = uint8(grey + 2 * randn(480, 640));
            if S.dark % the camera cuts off the noise
                grey(:, 101:end) = 16;
            end
            I = cat(3, grey, grey, grey);
        end
    end
end
