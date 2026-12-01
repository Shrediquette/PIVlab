classdef mock_imaq_source < matlab.mixin.SetGet
    %MOCK_IMAQ_SOURCE Camera properties of a simulated OPTOcam 2/80 or 20/9 (videoinput.Source in the capture tests).
    %   Only the properties that the PIVlab drivers use; setting any other property is an error (like a
    %   misspelled property of the real camera).
    properties
        DeviceSerialNumber = ''
        DeviceModelName = ''          % identifies the OPTOcam model (PIVlab_capture_OPTOcam_model)
        DeviceLinkThroughputLimitMode = 'Off'
        DeviceLinkThroughputLimit = 0
        ExposureMode = 'Timed'
        ExposureTime = 10000
        TriggerSource = 'Line1'
        TriggerSelector = 'FrameStart'
        TriggerMode = 'Off'
        LineSelector = 'Line1'
        LineSource = ''
        LineMode = 'Input'
        LineInverter = 'False'
        ReverseX = 'False'
        ReverseY = 'False'
        Gain = 0
        AcquisitionFrameRateEnable = 'False'
        AcquisitionFrameRate = 100
        SensorReadoutTime = 6000      % us: about 160 fps maximum (full sensor)
        BslExposureStartDelay = 100
        DeviceTemperature = 40
        DeviceFirmwareVersion = 'mock/1.0'
        TriggerActivation = 'RisingEdge'
        mvShutterMode = 'mvGlobalShutter' % OPTOcam 20/9: 'mvPivShutter' = double frame
        ChunkModeActive = 'False'     % 'True': getdata delivers the camera timestamp of every frame
        ChunkSelector = 'Image'
        ChunkEnable = 'True'
        mvResultingFrameRate = 40
        BinningHorizontal = 1
        BinningVertical = 1
        BinningHorizontalMode = 'Sum'
        BinningVerticalMode = 'Sum'
        commands = {}                 % executeCommand calls (test statistics)
        connected = true              % false: the camera was unplugged and plugged in again (the object is stale)
    end
    methods
        function obj = mock_imaq_source(serial, model_name)
            obj.DeviceSerialNumber = serial;
            obj.DeviceModelName = model_name;
        end
        function executeCommand(obj, command)
            obj.commands{end + 1} = char(command);
        end
        function info = propinfo(obj, ~)
            % ExposureTime limits in us; a stale camera reports 0 as maximum, like the real one
            info.ConstraintValue = [20 10000000];
            if ~obj.connected
                info.ConstraintValue = [0 0];
            end
        end
        function set.ExposureTime(obj, value)
            if ~obj.connected %#ok<MCSUP>
                error('mock:imaq:stale', '''ExposureTime'' value must be less than or equal to 0.');
            end
            obj.ExposureTime = value;
        end
    end
end
