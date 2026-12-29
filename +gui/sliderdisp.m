function sliderdisp(target_axis) %this is the most important function, doing all the displaying
% while the frame is drawn, limit changes do not draw it again (plot.limits_changed)
was_drawing = gui.retr('drawing_frame');
gui.put('drawing_frame', true);
try
    draw_frame(target_axis);
catch ME
    gui.put('drawing_frame', was_drawing);
    rethrow(ME)
end
gui.put('drawing_frame', was_drawing);
end

function draw_frame(target_axis)
handles=gui.gethand;
toggler=gui.retr('toggler');
selected=2*floor(get(handles.fileselector, 'value'))-(1-toggler);
filepath=gui.retr('filepath');
capturing=gui.retr('capturing');

if isempty(capturing)
    capturing=0;
end
if capturing==0
    filepath = import.Check_if_image_files_exist(filepath, selected);
    currentframe=2*floor(get(handles.fileselector, 'value'))-1;
    %display derivatives if available and desired...
    displaywhat=gui.retr('displaywhat');
    if plot.is_turbulence(displaywhat) && ismember((currentframe+1)/2,plot.turbulence_frames)
        plot.derivative_calc((currentframe+1)/2,displaywhat,0) %always with the current calibration and reference velocity
    end
    derived=gui.retr('derived');
    if ~isempty(derived) && size(derived,2)>=(currentframe+1)/2 && displaywhat > 1 && size(derived,1)>=displaywhat-1 && numel(derived{displaywhat-1,(currentframe+1)/2})>0 %derived parameters requested and existant
        colors_cell = gui.vec_preset_colors();
        vectorcolor = colors_cell{get(handles.deriv_color, 'Value'), 2};
    else
        colors_cell = gui.vec_preset_colors();
        valid_color_idx = get(handles.valid_color, 'Value');
        if valid_color_idx > size(colors_cell,1)
            % Entry past the preset colors is "Magnitude": color each vector by
            % its velocity magnitude. plot.vectors detects this by type.
            % Deliberately only offered for valid_color, never deriv_color, so
            % it can never compete with the scalar overlay's colormap.
            vectorcolor = 'magnitude';
        else
            vectorcolor = colors_cell{valid_color_idx, 2};
        end
    end
    delete(findobj(target_axis,'tag', 'derivhint'));
    if size(filepath,1)>0
        % The welcome-screen Basic/Advanced buttons sit over the logo; once
        % real data is displayed on the axis they must not float over it.
        % (Mid-session mode switching remains available via the View menu.)
        delete(findobj(getappdata(0,'hgui'),'Tag','mode_btn_basic'));
        delete(findobj(getappdata(0,'hgui'),'Tag','mode_btn_advanced'));
        if get(handles.zoomon,'Value')==1
            set(handles.zoomon,'Value',0);
            gui.zoomon_Callback(handles.zoomon)
        end
        if get(handles.panon,'Value')==1
            set(handles.panon,'Value',0);
            gui.panon_Callback(handles.panon)
        end
        xzoomlimit=gui.retr('xzoomlimit');
        yzoomlimit=gui.retr('yzoomlimit');
        % Stereo-PIV panel: a disparity display is drawn on the particle image only (no derived map, no vectors)
        stereo_mode = isequal(gui.retr('stereomode'), 1);
        disparity_key = 'image';
        if stereo_mode && target_axis==gui.retr('pivlab_axis') && strcmp(get(handles.multip30, 'Visible'), 'on')
            disparity_key = stereo.disparity_display_popup(handles);
        end
        if target_axis==gui.retr('pivlab_axis') && validate.residual_map_shown(handles)
            disparity_key = 'residual_raw'; % stereo based validation: residual of the unvalidated result
        end
        disparity_display = ~strcmp(disparity_key, 'image');
        %profile on
        [~, image_size] = plot.draw_pixel_background_overlay(target_axis,displaywhat, selected, handles, currentframe, disparity_display); %full resolution size (large images are drawn at screen resolution)
        if target_axis==gui.retr('pivlab_axis')
            acquisition.set_image_area('loaded'); % CAM button: camera switch of the loaded images
        end
        %profile viewer
        axis (target_axis,'image');
        % Fixed limits before anything is drawn on the image: with automatic limits, the axes grow with vectors that
        % reach over the image border (as soon as the limits are read), and the vectors are not clipped.
        set(target_axis,'XLim',target_axis.XLim,'YLim',target_axis.YLim)
        set(target_axis,'ytick',[])
        set(target_axis,'xtick',[])
        filename=gui.retr('filename');
        gui.set_bg_color_for_mean_imgs(currentframe, handles);
        if gui.retr('video_selection_done') == 0
            set (handles.filenameshow, 'string', ['Frame (' int2str(floor(get(handles.fileselector, 'value'))) '/' int2str(size(filepath,1)/2) '):' sprintf('\n') filename{selected}]);
            set (handles.filenameshow, 'tooltipstring', filepath{selected});
        else %video loaded
            video_frame_selection=gui.retr('video_frame_selection');
            set (handles.filenameshow, 'string', ['Frame (' int2str(floor(get(handles.fileselector, 'value'))) '/' int2str(size(filepath,1)/2) '):' sprintf('\n') filename{selected}]);
            %set (handles.filenameshow, 'string', ['Frame (' int2str(floor(get(handles.fileselector, 'value'))) '/' int2str(numel(video_frame_selection)/2) '):' sprintf('\n') filename]);
            set (handles.filenameshow, 'tooltipstring', filepath{selected});
        end
        if strncmp(get(handles.multip06, 'visible'), 'on',2) || strncmp(get(handles.multip23, 'visible'), 'on',2) || strncmp(get(handles.multip32, 'visible'), 'on',2) %if in data validation panel
            validate.count_discarded_data
        end
        % also while another panel is open (new images loaded from there), so the Input data panel is never outdated
        imsize_string = ['Image size: ' int2str(image_size(2)) '*' int2str(image_size(1)) 'px'];
        if ~strcmp(get(handles.imsize, 'string'), imsize_string)
            set(handles.imsize, 'string', imsize_string)
        end

        roirect=gui.retr('roirect');
        if size(roirect,2)>1
            roi.dispStaticROI(target_axis);
        end

        resultslist=gui.retr('resultslist');
        if ~disparity_display
            plot.display_manual_markers(target_axis,handles);
        end
        if ~disparity_display && size(resultslist,2)>=(currentframe+1)/2 && numel(resultslist{1,(currentframe+1)/2})>0
            [x, y, u, v, typevector, w] = plot.get_desired_u_and_v(resultslist, currentframe); %w: stereo-PIV, [] in 2D
            [u, v] = plot.get_highpassed_vectors(handles, u, v);
            [vecskip, vecscale] = plot.scale_vector_display(handles, x, y, u, v);
            [q, q2] = plot.vectors(target_axis,handles, vecskip, x, typevector, y, u, vecscale, v, vectorcolor);
            plot.streamlines(target_axis,u, v, typevector, x, y, handles);

            if target_axis==gui.retr('pivlab_axis')
                img_handle=findobj(target_axis,'type','image');
                set(img_handle, 'ButtonDownFcn', @gui.veclick, 'PickableParts', 'visible');
                set(q, 'ButtonDownFcn', @gui.veclick, 'PickableParts', 'visible');
                set(q2, 'ButtonDownFcn', @gui.veclick, 'PickableParts', 'visible');
            end
            if strncmp(get(handles.multip14, 'visible'), 'on',2) %statistics panel visible
                plot.update_Stats (x,y,u,v,w);
            end
            if strncmp(get(handles.multip12, 'visible'), 'on',2) || strncmp(get(handles.multip17, 'visible'), 'on',2) %extract poly panel visible
                %draw extraction polygon when frame was changed.
                delete(findobj(target_axis,'tag', 'extractpoint'));
                delete(findobj(target_axis,'tag', 'extractline'));
                delete(findobj(target_axis,'tag', 'circstring'));
                delete(findobj(target_axis,'Tag', 'extract_poly'))
                delete(findobj(target_axis,'Tag', 'extract_poly_area'))

                xposition = gui.retr('xposition');
                yposition = gui.retr('yposition');
                extract_type = gui.retr('extract_type');
                if ~isempty(xposition) && ~isempty(yposition) && ~isempty(extract_type)
                    extract.update_display(extract_type, xposition, yposition, target_axis)
                end
            end
            plot.manually_discarded_vectors(target_axis,handles, x, y);
        end
        mask.redraw_masks
        if target_axis==gui.retr('pivlab_axis')
            if stereo_mode && (strcmp(get(handles.multip30, 'Visible'), 'on') || disparity_display) % Stereo-PIV panel: disparity displays; stereo based validation: residual map
                stereo.draw_disparity(target_axis, disparity_key)
            elseif isequal(gui.retr('stereo_colorbar_room'), true)
                stereo.draw_disparity(target_axis, 'image') % panel closed: no more room for the colour bar of a display
            end
            if stereo_mode
                stereo.draw_camera_label(target_axis) % stereo-PIV: which camera is shown
            end
        end
        if isempty(xzoomlimit)==0
            set(target_axis,'xlim',xzoomlimit)
            set(target_axis,'ylim',yzoomlimit)
        end
        if strncmp(get(handles.multip04, 'visible'), 'on',2) %piv settings panel visible
            piv.dispinterrog
        end
        plot.overlay_layout(target_axis) % the reference vector and the zoom are known now
        drawnow;
    end
end
end
