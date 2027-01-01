function calibROI_Callback (~,~,~)
handles=gui.gethand;
if PIVlab_capture_OPTOcam_missing %"OPTOcam" selected, but none was found
	return
end
gui.put('capturing',0);
camera_type=gui.retr('camera_type');
binning=gui.retr('binning');
if isempty(binning)
    binning=1;
end
if strcmp(camera_type,'pco_pixelfly') || strcmp(camera_type,'chronos')  %ROI selection not yet available for pixelfly and chronos
    gui.custom_msgbox('error',getappdata(0,'hgui'),'Not available','ROI selection is not (yet) available for the selected camera type.','modal');
end

if strcmp(camera_type,'flir')
    gui.custom_msgbox('error',getappdata(0,'hgui'),'Not available','ROI selection for the FLIR camera series will be implemented soon!','modal');
end

if strcmp(camera_type,'OPTRONIS')
    camera_sub_type_ver = gui.retr('camera_sub_type');
    if verLessThan('matlab','25') && ~endsWith(camera_sub_type_ver, '-bitflow')
        gui.custom_msgbox('error',getappdata(0,'hgui'),'Not available','ROI selection for the OPTRONIS can only be done with Matlab versions > R2025a.','modal');
        camera_type='NaN'; %prevent execution of ROI selection for versions < R2025a
    end
end
if strcmp(camera_type,'pco_panda') || strcmp(camera_type,'pco_edge26') || strcmp(camera_type,'basler') || strcmp(camera_type,'OPTOcam') || strcmp(camera_type,'OPTOcam_20_9') || strcmp(camera_type,'OPTOcam_2_80_v2') || strcmp(camera_type,'OPTRONIS')
    try
        expos=round(str2num(get(handles.ac_expo,'String'))*1000);
    catch
        set(handles.ac_expo,'String','100');
        expos=100000;
    end
    projectpath=get(handles.ac_project,'String');
    capture_ok=acquisition.check_project_path(projectpath,'calibration');
    if capture_ok==1
        %no overlays during the ROI selection; they stay unticked afterwards
        set(handles.ac_displ_sharp,'Value',0);
        set(handles.ac_displ_grid,'Value',0);
        set(handles.calib_dolivedetect,'Value',0);
        set(handles.ac_realtime_PIV,'Value',0);
        acquisition.display_cam_overlay_Callback(handles.ac_displ_sharp);
        acquisition.display_cam_overlay_Callback(handles.ac_displ_grid);
        preproc.cam_live_detect_Callback(handles.calib_dolivedetect);
        gui.toolsavailable(0,'Capturing an image for the ROI selection...');drawnow
        gui.put('cancel_capture',0);
        gui.put('capturing',1);
        max_cam_res=gui.retr('max_cam_res');
        if strcmp(camera_type,'pco_panda') ||strcmp(camera_type,'pco_edge26')
            try
                [~, roi_image,~]=PIVlab_capture_pco(6,expos,'oneimage_calibration',projectpath,binning,[1,1, max_cam_res(1)/binning,max_cam_res(2)/binning],camera_type);
            catch ME
                disp(ME)
                gui.custom_msgbox('error',getappdata(0,'hgui'),'Camera not connected','Camera not connected','modal');
                gui.displogo
                capture_ok=0;
            end
        elseif strcmp(camera_type,'basler')
            [errorcode, caliimg]=PIVlab_capture_basler_calibration_image(1,expos,[1,1,max_cam_res]);
        elseif strcmp(camera_type,'OPTOcam')
            try
                if acquisition.camera_view() == 2 %stereo, CAM 2 shown: the ROI is drawn on the image of camera 2
                    [errorcode, caliimg]=PIVlab_capture_OPTOcam_calibration_image(1,expos,[1,1,max_cam_res],2);
                    caliimg=only_camera(caliimg,2,errorcode);
                else
                    [errorcode, caliimg]=PIVlab_capture_OPTOcam_calibration_image(1,expos,[1,1,max_cam_res]);
                end
            catch ME
                PIVlab_capture_OPTOcam_capture_error(ME,'2_80'); %returns only if an OPTOcam 20/9 is connected instead (GUI switched to it)
                errorcode=1; caliimg=[];
            end
            if errorcode ~= 0
                capture_ok=0; %camera not found or swapped: no ROI selection on an empty image
            end
        elseif strcmp(camera_type,'OPTOcam_20_9')
            % returns after the first REAL camera frame (the preview placeholder image is skipped)
            try
                if acquisition.camera_view() == 2 %stereo, CAM 2 shown: the ROI is drawn on the image of camera 2
                    [errorcode, caliimg]=PIVlab_capture_OPTOcam_20_9_calibration_image(1,expos,[1,1,max_cam_res/binning],2);
                    caliimg=only_camera(caliimg,2,errorcode);
                else
                    [errorcode, caliimg]=PIVlab_capture_OPTOcam_20_9_calibration_image(1,expos,[1,1,max_cam_res/binning]);
                end
            catch ME
                PIVlab_capture_OPTOcam_capture_error(ME,'20_9'); %returns only if an OPTOcam 2/80 is connected instead (GUI switched to it)
                errorcode=1; caliimg=[];
            end
            if errorcode ~= 0
                capture_ok=0; %camera not found or swapped: no ROI selection on an empty image
            end
        elseif strcmp(camera_type,'OPTOcam_2_80_v2')
            % returns after the first REAL camera frame (the preview placeholder image is skipped)
            try
                if acquisition.camera_view() == 2 %stereo, CAM 2 shown: the ROI is drawn on the image of camera 2
                    [errorcode, caliimg]=PIVlab_capture_OPTOcam_2_80_v2_calibration_image(1,expos,[1,1,max_cam_res/binning],2);
                    caliimg=only_camera(caliimg,2,errorcode);
                else
                    [errorcode, caliimg]=PIVlab_capture_OPTOcam_2_80_v2_calibration_image(1,expos,[1,1,max_cam_res/binning]);
                end
            catch ME
                PIVlab_capture_OPTOcam_capture_error(ME,'2_80_v2'); %returns only if another OPTOcam model is connected instead (GUI switched to it)
                errorcode=1; caliimg=[];
            end
            if errorcode ~= 0
                capture_ok=0; %camera not found or swapped: no ROI selection on an empty image
            end
        elseif strcmp(camera_type,'OPTRONIS')
            expos=round(str2num(get(handles.ac_expo,'String'))*1000);
            camera_sub_type=gui.retr('camera_sub_type');
            if endsWith(camera_sub_type, '-bitflow') && startsWith(camera_sub_type,'CyclonePlus')
                [errorcode, caliimg]=PIVlab_capture_OPTRONIS_plus_bitflow_calibration_image(1,expos,[1,1,max_cam_res]); %CyclonePlus free runs in live mode, no synchronizer signal needed
            elseif endsWith(camera_sub_type, '-bitflow')
                if acquisition.camera_view() == 2 %stereo, CAM 2 shown: the ROI is drawn on the image of camera 2 (only camera 2 is opened)
                    [errorcode, caliimg]=PIVlab_capture_OPTRONIS_bitflow_calibration_image(1,expos,[1,1,max_cam_res],2,2);
                else
                    [errorcode, caliimg]=PIVlab_capture_OPTRONIS_bitflow_calibration_image(1,expos,[1,1,max_cam_res]);
                end
            elseif startsWith(camera_sub_type,'CyclonePlus')
                [errorcode, caliimg]=PIVlab_capture_OPTRONIS_plus_calibration_image(1,expos,[1,1,max_cam_res]); %CyclonePlus free runs in live mode, no synchronizer signal needed
            else
                disp('single image capture with synchronizer toggled on...')
                acquisition.control_simple_sync_serial(0,1); %OPTRONIS requires synchronizer signal because free run mode cannot be set from matlab.
                [errorcode, caliimg]=PIVlab_capture_OPTRONIS_calibration_image(1,expos,[1,1,max_cam_res]);
                acquisition.control_simple_sync_serial(0,2);
            end

            %acquisition.control_simple_sync_serial(0,1); %OPTRONIS requires synchronizer signal because free run mode cannot be set from matlab.
            %[errorcode, caliimg]=PIVlab_capture_OPTRONIS_calibration_image(1,expos,[1,1,max_cam_res]);
            %acquisition.control_simple_sync_serial(0,2);
        end
        gui.put('capturing',0);
        gui.toolsavailable(1);

        if capture_ok==1
			target_axis=gui.retr('pivlab_axis');
            displaysize_x=floor(get(target_axis,'XLim'));
            displaysize_y=floor(get(target_axis,'YLim'));
            ac_ROI_general=gui.get_preference('ac_ROI_general',[]); %camera ROI used last time

            bla=findobj(target_axis,'type','image');
            full_frame=getappdata(bla,'frame'); %acquisition.show_frame draws only the visible part at screen resolution: the ROI needs the full frame
            if ~isempty(full_frame)
                set(bla,'CData',full_frame,'XData',[1 size(full_frame,2)],'YData',[1 size(full_frame,1)]);
                rmappdata(bla,'frame'); %the contrast-stretched image below stays (acquisition.redraw_camera_images skips images without a frame)
            end
            current_image_size=size(bla.CData);
            if isempty(ac_ROI_general)
                if strcmp(camera_type,'OPTOcam_20_9') || strcmp(camera_type,'OPTOcam_2_80_v2')
                    ac_ROI_general=[0.5,0.5,current_image_size(2),current_image_size(1)]; %default ROI = whole displayed image (it is already binned)
                else
                    ac_ROI_general=[0.5,0.5,current_image_size(2)/binning,current_image_size(1)/binning]; %1 Hz default ROI
                end
            end
            gui.put('doing_roi',1)
            stretched_image=adapthisteq(mat2gray(double(bla.CData)));
            bla.CData=stretched_image;
            %clim([min(stretched_image(:)) max(stretched_image(:))]);
            clim auto
            ac_ROI_general_handle = drawrectangle(target_axis,'Position',ac_ROI_general,'LabelVisible','hover','Deletable',0,'DrawingArea',[1 1 current_image_size(2) current_image_size(1)],'tag','new_ROImethod','StripeColor','y');
            addlistener(ac_ROI_general_handle,'MovingROI',@(src,evt)roi.ROIallevents(src,evt,camera_type,max_cam_res));
            addlistener(ac_ROI_general_handle,'ROIMoved',@(src,evt)roi.ROIallevents(src,evt,camera_type,max_cam_res));
            evt.EventName='ROIMoved';
            evt.CurrentPosition=ac_ROI_general;
            roi.ROIallevents(ac_ROI_general_handle,evt,camera_type,max_cam_res)

            plot.overlay_text(target_axis,'roi_hint',{'Right click: presets','Double click: apply the ROI'},'bottom left','normal');

            c_menu = uicontextmenu;
            ac_ROI_general_handle.UIContextMenu = c_menu;

            if strcmp(camera_type,'pco_edge26')
                m0 = uimenu(c_menu,'Label','pco.edge 26 DS 70 Hz','Callback',{@roi.setdefaultroi,[5120 5120]});
                m1 = uimenu(c_menu,'Label','pco.edge 26 DS 100 Hz','Callback',{@roi.setdefaultroi,[4288 3296]});
                m2 = uimenu(c_menu,'Label','pco.edge 26 DS 180 Hz','Callback',{@roi.setdefaultroi,[2400 1920]});
                m3 = uimenu(c_menu,'Label','pco.edge 26 DS 300 Hz','Callback',{@roi.setdefaultroi,[1920 1080]});
                m4 = uimenu(c_menu,'Label','pco.edge 26 DS 750 Hz','Callback',{@roi.setdefaultroi,[608 448]});
            end
            if strcmp(camera_type,'pco_panda')
                m0 = uimenu(c_menu,'Label','pco.panda 45 Hz','Callback',{@roi.setdefaultroi,[480 340]});
                m1 = uimenu(c_menu,'Label','pco.panda 22.5 Hz','Callback',{@roi.setdefaultroi,[720 576]});
                m2 = uimenu(c_menu,'Label','pco.panda 15 Hz','Callback',{@roi.setdefaultroi,[1200 896]});
                m3 = uimenu(c_menu,'Label','pco.panda 7.5 Hz','Callback',{@roi.setdefaultroi,[2400 1904]});
                m4 = uimenu(c_menu,'Label','pco.panda 5 Hz','Callback',{@roi.setdefaultroi,[4000 3000]});
                m5 = uimenu(c_menu,'Label','pco.panda 3 Hz','Callback',{@roi.setdefaultroi,[4296 3296]});
                m6 = uimenu(c_menu,'Label','pco.panda 1.5 Hz','Callback',{@roi.setdefaultroi,[5120 5120]});
                m7 = uimenu(c_menu,'Label','Enter ROI','Callback',{@roi.setdefaultroi,[]});
            end
            if strcmp(camera_type,'basler')
                m0 = uimenu(c_menu,'Label','Basler 2048x1088','Callback',{@roi.setdefaultroi,[2048 1088]});
                m1 = uimenu(c_menu,'Label','Basler 1280x720','Callback',{@roi.setdefaultroi,[1280 720]});
                m2 = uimenu(c_menu,'Label','Basler 1024x1024','Callback',{@roi.setdefaultroi,[1024 1024]});
                m3 = uimenu(c_menu,'Label','Basler 640x480','Callback',{@roi.setdefaultroi,[640 480]});
                m4 = uimenu(c_menu,'Label','Enter ROI','Callback',{@roi.setdefaultroi,[]});
            end
            if strcmp(camera_type,'OPTOcam')
                m0 = uimenu(c_menu,'Label','OPTOcam 1936x1216 (8bit: 160 fps, 12bit: 80 fps)','Callback',{@roi.setdefaultroi,[1936 1216]});
                m1 = uimenu(c_menu,'Label','Enter ROI','Callback',{@roi.setdefaultroi,[]});
            end
            if strcmp(camera_type,'OPTOcam_20_9')
                m0 = uimenu(c_menu,'Label','OPTOcam 20/9 4512x4512 (8bit: 9 fps, 12bit: 5 fps)','Callback',{@roi.setdefaultroi,[4512 4512]});
                m1 = uimenu(c_menu,'Label','OPTOcam 20/9 2184x2184 (8bit: 21 fps, 12bit: 17 fps)','Callback',{@roi.setdefaultroi,[2184 2184]});
                m2 = uimenu(c_menu,'Label','OPTOcam 20/9 1504x1504 (8bit: 30 fps, 12bit: 25 fps)','Callback',{@roi.setdefaultroi,[1504 1504]});
                m3 = uimenu(c_menu,'Label','OPTOcam 20/9 1000x1000 (8bit: 43 fps, 12bit: 36 fps)','Callback',{@roi.setdefaultroi,[1000 1000]});
                m4 = uimenu(c_menu,'Label','OPTOcam 20/9 608x584 (8bit: 68 fps, 12bit: 57 fps)','Callback',{@roi.setdefaultroi,[608 584]});
                m5 = uimenu(c_menu,'Label','Enter ROI','Callback',{@roi.setdefaultroi,[]});
            end
            if strcmp(camera_type,'OPTOcam_2_80_v2')
                m0 = uimenu(c_menu,'Label','OPTOcam 2/80 v2 1936x1216 (8bit: 160 fps, 12bit: 100 fps)','Callback',{@roi.setdefaultroi,[1936 1216]});
                m1 = uimenu(c_menu,'Label','Enter ROI','Callback',{@roi.setdefaultroi,[]});
            end

            if strcmp(camera_type,'OPTRONIS')
                camera_sub_type=gui.retr('camera_sub_type');
                switch strrep(camera_sub_type, '-bitflow', '')
                    case 'Cyclone-2-2000-M'
                        m0 = uimenu(c_menu,'Label','Cyclone-2-2000-M 1920x1080 (max. 2000 fps)','Callback',{@roi.setdefaultroi,[1920 1080]});
                        if ~verLessThan('matlab','25') || endsWith(camera_sub_type,'-bitflow')
                            m2 = uimenu(c_menu,'Label','Cyclone-2-2000-M 1792x480 (max. 5000 fps)','Callback',{@roi.setdefaultroi,[1792 480]});
                            m3 = uimenu(c_menu,'Label','Cyclone-2-2000-M 1024x240 (max. 10000 fps)','Callback',{@roi.setdefaultroi,[1024 240]});
                        end
                        m4 = uimenu(c_menu,'Label','Enter ROI','Callback',{@roi.setdefaultroi,[]});
                    case 'Cyclone-1HS-3500-M'
                        m0 = uimenu(c_menu,'Label','Cyclone-1HS-3500-M 1280x860 (max. 3500 fps)','Callback',{@roi.setdefaultroi,[1280 860]});
                        if ~verLessThan('matlab','25') || endsWith(camera_sub_type,'-bitflow')
                            m2 = uimenu(c_menu,'Label','Cyclone-1HS-3500-M 1280x320 (max. 9200 fps)','Callback',{@roi.setdefaultroi,[1280 320]});
                            m3 = uimenu(c_menu,'Label','Cyclone-1HS-3500-M 1280x240 (max. 12200 fps)','Callback',{@roi.setdefaultroi,[1280 240]});
                        end
                        m4 = uimenu(c_menu,'Label','Enter ROI','Callback',{@roi.setdefaultroi,[]});
                    case 'Cyclone-25-150-M'
                        m0 = uimenu(c_menu,'Label','Cyclone-25-150-M 5120x5120 (max. 145 fps)','Callback',{@roi.setdefaultroi,[5120 5120]});
                        if ~verLessThan('matlab','25') || endsWith(camera_sub_type,'-bitflow')
                            m1 = uimenu(c_menu,'Label','Cyclone-25-150-M 5120x2160 (max. 300 fps)','Callback',{@roi.setdefaultroi,[5120 2160]});
                            m2 = uimenu(c_menu,'Label','Cyclone-25-150-M 5120x1080 (max. 650 fps)','Callback',{@roi.setdefaultroi,[5120 1080]});
                            m3 = uimenu(c_menu,'Label','Cyclone-25-150-M 5120x720 (max. 1000 fps)','Callback',{@roi.setdefaultroi,[5120 720]});
                        end
                        m4 = uimenu(c_menu,'Label','Enter ROI','Callback',{@roi.setdefaultroi,[]});
                    case 'CyclonePlus-25-M'
                        m0 = uimenu(c_menu,'Label','CyclonePlus-25-M 5120x5120 (max. 149 fps)','Callback',{@roi.setdefaultroi,[5120 5120]});
                        m1 = uimenu(c_menu,'Label','CyclonePlus-25-M 5120x2160 (max. 353 fps)','Callback',{@roi.setdefaultroi,[5120 2160]});
                        m2 = uimenu(c_menu,'Label','CyclonePlus-25-M 5120x1080 (max. 696 fps)','Callback',{@roi.setdefaultroi,[5120 1080]});
                        m3 = uimenu(c_menu,'Label','CyclonePlus-25-M 5120x720 (max. 1029 fps)','Callback',{@roi.setdefaultroi,[5120 720]});
                        m4 = uimenu(c_menu,'Label','Enter ROI','Callback',{@roi.setdefaultroi,[]});
                    otherwise
                end
            end

            position = acquisition.customWait(ac_ROI_general_handle);

            gui.put('ac_ROI_general_handle',ac_ROI_general_handle);
            gui.put('doing_roi',0)

            position=round(position);
            c=roi.get_roi_constraints(camera_type,max_cam_res);
            [position(1),position(2),position(3),position(4)] = ...
            roi.snap_roi(position(1),position(2),position(3),position(4),c);
           
            ac_ROI_general=position;

            gui.put('ac_ROI_general',ac_ROI_general);
            gui.set_preference('ac_ROI_general',ac_ROI_general);
            delete(ac_ROI_general_handle)
            delete(findobj('tag','roi_hint'))
            rectangle('Position',position,'EdgeColor','y','linewidth',2)

            % clear camera calibration, which has become invalid as the camera image size has changed
            handles.calib_usecalibration.Value = 0;
            gui.put('cameraParams',[]);
            gui.put('cam_selected_target_images',[]);

            % the ROI changes the RAM needed per image pair: refresh the red/white image amount box
            if ~isequal(gui.retr('capturing'),1) %image_amount_Callback calls imaqreset, which would kill a running preview
                acquisition.image_amount_Callback
            end

            if strcmp(camera_type,'pco_panda') || strcmp(camera_type,'pco_edge26')
                %% jetzt nochmal mit finalen einstellungen bild capturen zum messen der framerate...
                %Camera fps
                ac_fps_value=get(handles.ac_fps,'Value');
                ac_fps_str=get(handles.ac_fps,'String');
                cam_fps=str2double(ac_fps_str(ac_fps_value));
                ac_ROI_general=gui.retr('ac_ROI_general');
                [~,~,framerate_max]=PIVlab_capture_pco(6,gui.retr('f1exp_cam'),'oneimage_PIV',projectpath,binning,ac_ROI_general,camera_type);
                delete(findobj('tag','roitxt'));
                target_axis=gui.retr('pivlab_axis');
                xmin=ac_ROI_general(1);
                ymin=ac_ROI_general(2);
                xmax=ac_ROI_general(1)+ac_ROI_general(3)-1;
                ymax=ac_ROI_general(2)+ac_ROI_general(4)-1;
                image(adapthisteq(roi_image(ymin:ymax,xmin:xmax)), 'parent',target_axis, 'cdatamapping', 'scaled');colormap(ancestor(target_axis,'figure'),'gray');axis(target_axis,'image')
                plot.overlay_text(target_axis,'roitxt',['Max framerate: ' num2str(round(framerate_max,2)) ' Hz'],'top left','normal');
            end
            set(handles.ac_realtime,'Value',0);%reset realtime roi
            gui.put('do_realtime',0);
        end
    end
end
function caliimg = only_camera(caliimg,k,errorcode)
%Stereo live image of both cameras -> only camera k is kept in the image area (ROI selection on its image)
if errorcode ~= 0 || ~iscell(caliimg)
	return
end
caliimg = caliimg{k};
target_axis = gui.retr('pivlab_axis');
imgs = findobj(target_axis,'type','image');
for i = 1:numel(imgs)
	if isequal(getappdata(imgs(i),'camera'),k)
		w = size(imgs(i).CData,2);
		h = size(imgs(i).CData,1);
		set(imgs(i),'XData',[1 w],'YData',[1 h]);
		setappdata(imgs(i),'x_offset',0);
		setappdata(imgs(i),'hidden',false);
	else
		delete(imgs(i));
	end
end
delete(findobj(target_axis,'Tag','capture_camera_label'));
set(target_axis,'XLim',[0.5 w+0.5],'YLim',[0.5 h+0.5]);
