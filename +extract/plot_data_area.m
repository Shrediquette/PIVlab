function [returned_data, returned_header]=plot_data_area(currentframe,refreshdisplay)
%returned_data=cell(0);
returned_data=[]; %also when nothing can be extracted (no area drawn, frame not analyzed)
returned_header=[];
handles=gui.gethand;
resultslist=gui.retr('resultslist');
if size(resultslist,2)<currentframe || numel(resultslist{1,currentframe})==0
	if refreshdisplay
		gui.custom_msgbox('error',getappdata(0,'hgui'),'Error','This frame has not been analyzed yet.','modal');
	end
	return
end
extractwhat=get(handles.extraction_choice_area,'Value');
id=extract.selected_id(handles.extraction_choice_area);
maptoget=extract.derived_map(currentframe,id,refreshdisplay);
if isempty(maptoget)
	return
end

xposition=gui.retr('xposition');
yposition=gui.retr('yposition');
extract_type = gui.retr('extract_type');
if ~strcmp(extract_type,'extract_poly_area') && ~strcmp(extract_type,'extract_rectangle_area') && ~strcmp(extract_type,'extract_circle_area') && ~strcmp(extract_type,'extract_circle_series_area')
	if refreshdisplay
		gui.custom_msgbox('error',getappdata(0,'hgui'),'Error','No area was drawn. Click ''Draw!'' on the left panel to start drawing an extraction area.','modal');
	end
else
	if (gui.retr('calu')==1 || gui.retr('calu')==-1) && gui.retr('calxy')==1
		distunit='px^2';
	else
		distunit='m^2';
	end
	if (gui.retr('calu')==1 || gui.retr('calu')==-1) && gui.retr('calxy')==1
		distunit_2=' px';
	else
		distunit_2=' m';
	end

	current=get(handles.extraction_choice_area,'string');
	current=current{extractwhat};
	currentstripped=current(1:strfind(current,'[')-1);

	unitpar=get(handles.extraction_choice_area,'string');
	unitpar=unitpar{get(handles.extraction_choice_area,'value')};
	%unitpar=unitpar(strfind(unitpar,'[')+1:end-1);
	idx_in=strfind(unitpar,'in '); if ~isempty(idx_in); unitpar=unitpar(idx_in(end)+3:end); end

	if size(resultslist,2)>=currentframe && numel(resultslist{1,currentframe})>0 %if there is data in the current frame
		%vector direction is a circular quantity: it must be interpolated via
		%cos/sin, otherwise bilinear interpolation ramps straight through the
		%+-180 deg branch cut and invents angles that exist nowhere in the data.
		is_it_vector_direction = double(id==11);
		maptoget=plot.rescale_maps_nan(maptoget,is_it_vector_direction,currentframe);
		if strcmp(extract_type,'extract_poly_area') || strcmp(extract_type,'extract_rectangle_area') || strcmp(extract_type,'extract_circle_area')
			BW=extract.convert_roi_to_binary(xposition,yposition,extract_type,size(maptoget));
			area=extract.get_area_of_selection(BW,maptoget,1);
			mean_value=extract.get_mean_of_selection(BW,maptoget,is_it_vector_direction);
			area_integral=extract.get_integral_of_selection(BW,maptoget);
			returned_header = {strjoin({'Area (' distunit ')'},''),strjoin({'Mean (' unitpar ')'},'') , strjoin({'Integral (' unitpar '*' distunit ')'},'')};
			returned_data = {area, mean_value, area_integral};
		elseif strcmp(extract_type,'extract_circle_series_area')
			%draw circles as displayed
			x=resultslist{1,currentframe};
			stepsize=ceil((x(1,2)-x(1,1)));
			radii=[linspace(stepsize,yposition-stepsize,round(((yposition-stepsize)/stepsize))) yposition];
			length = 2*radii*pi; %column vector with the lengths of the circle series
			%convert circular roi object to series of coordinates
			valtable=linspace(0,2*pi,361)';
			extraction_coordinates_x=zeros(size(valtable,1),numel(length)); %rows=coordinates of one circle, cols = the different circles of the series
			extraction_coordinates_y=zeros(size(valtable,1),numel(length));
			for i=1:size(valtable,1)
				for j=1:numel(length)
					extraction_coordinates_x (i,j)=sin(valtable(i,1))*radii(j)+xposition(1);
					extraction_coordinates_y (i,j)=cos(valtable(i,1))*radii(j)+xposition(2);
				end
			end
			BW=zeros(size(maptoget));
			returned_data=cell(size(extraction_coordinates_x,2),4);
			for i=1:size(extraction_coordinates_x,2)
				BW = poly2mask(extraction_coordinates_x(:,i),extraction_coordinates_y(:,i),size(maptoget,1),size(maptoget,2));
				area=extract.get_area_of_selection(BW,maptoget,1);
				mean_value=extract.get_mean_of_selection(BW,maptoget,is_it_vector_direction);
				area_integral=extract.get_integral_of_selection(BW,maptoget);
				old_string=get (handles.area_results,'String');
				returned_header = {strjoin({'Circle Nr.'},''),strjoin({'Area (' distunit ')'},''),strjoin({'Mean (' unitpar ')'},'') , strjoin({'Integral (' unitpar '*' distunit ')'},'')};
				returned_data{i,1}=i;
				returned_data{i,2}=area;
				returned_data{i,3}=mean_value;
				returned_data{i,4}=area_integral;
			end
		end
		if refreshdisplay
			old_color=get (handles.area_results,'Backgroundcolor');
			set(handles.area_results,'Backgroundcolor',[0.5 0.8 0.5]);
			pause(0.1)
			set(handles.area_results,'Backgroundcolor',old_color);
			outputstring=cell(0);
			for j = 1: size(returned_data,2)
				for jj=1:size(returned_data,1)
					outputstring{j,jj}=[num2str(returned_header{1,j}), ' = ' num2str(returned_data{jj,j})];
				end
			end
			set (handles.area_results,'String',outputstring)
		end
	end
end

