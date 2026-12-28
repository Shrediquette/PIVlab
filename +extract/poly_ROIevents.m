function poly_ROIevents(src,evt)
evname = evt.EventName;
handles=gui.gethand;
switch(evname)
	case{'MovingROI'}
		if strcmp(src.Tag,'extract_poly') || strcmp(src.Tag,'extract_poly_area')
			if size(src.Position,1)<6
				labelstring=[];
				for i = 1:size(src.Position,1)
					labelstring=[labelstring num2str(round(src.Position(i,1))) ',' num2str(round(src.Position(i,2))) ' ; ']; %#ok<AGROW>
				end
				src.Label = labelstring;
				if strcmp (src.LabelVisible,'off')
					src.LabelVisible = 'hover';
				end
			else
				if strcmp (src.LabelVisible,'hover')
					src.LabelVisible = 'off';
				end
			end
		end
	case{'ROIMoved'}
		if strcmp(src.Tag,'extract_poly') || strcmp(src.Tag,'extract_poly_area')
			gui.put('xposition',src.Position(:,1));
			gui.put('yposition',src.Position(:,2));
		end
		if strcmp(src.Tag,'extract_circle') || strcmp(src.Tag,'extract_circle_area')
			gui.put('xposition',src.Center);
			gui.put('yposition',src.Radius);
		end
		if strcmp(src.Tag,'extract_rectangle_area')
			gui.put('xposition',[src.Position(1) src.Position(3)]); %x and width of rectangle
			gui.put('yposition',[src.Position(2) src.Position(4)]); %y and height of rectangle
		end
		if strcmp(src.Tag,'extract_circle_series') ||strcmp(src.Tag,'extract_circle_series_area')
			delete(findobj(gui.retr('pivlab_axis'),'Tag',[src.Tag '_displayed_smaller_radii']))
			delete(findobj(gui.retr('pivlab_axis'),'Tag',[src.Tag '_max_circulation']))
			currentframe=floor(get(handles.fileselector, 'value'));
			pivlab_axis=gui.retr('pivlab_axis');
			resultslist=gui.retr('resultslist');
			x=resultslist{1,currentframe};
			extract.draw_circle_series(pivlab_axis,x,src.Center,src.Radius,[src.Tag '_displayed_smaller_radii'])
			gui.put('xposition',src.Center);
			gui.put('yposition',src.Radius);
		end
	case{'DeletingROI'}
		if strcmp(src.Tag,'extract_circle_series')
			delete(findobj(gui.retr('pivlab_axis'),'Tag',[src.Tag '_displayed_smaller_radii']))
		end
		delete(findobj(gui.retr('pivlab_axis'),'Tag',src.Tag))
		gui.put('xposition',[]);
		gui.put('yposition',[]);
		gui.put('extract_type',[]);
end

