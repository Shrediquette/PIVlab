function dispinterrog
handles=gui.gethand;
selected=2*floor(get(handles.fileselector, 'value'))-1;
filepath=gui.retr('filepath');
target_axis=gui.retr('pivlab_axis');
if numel(filepath)>1 && get(handles.algorithm_selection,'Value') ~= 4 %display only when files are loaded and not using wOFV
	% size of the corrected frame, stored by every frame display (import.note_image_size); reading
	% and undistorting a large frame only for its size took up to a second per settings change
	frame_size = gui.retr('size_of_the_image');
	if numel(frame_size) < 2
		[image_dummy,~]=import.get_img(selected);
		frame_size = size(image_dummy(:,:,1));
	end
	size_img(1)=frame_size(2)/2;
	size_img(2)=frame_size(1)/2;
	step=str2double(get(handles.pass1_step,'string'));

	delete(findobj(target_axis,'Type','hggroup')); %=vectors and scatter markers
	delete(findobj(target_axis,'tag','intareadispl'));
	centre(1)= size_img(2); %y
	centre(2)= size_img(1); %x

	intarea1=str2double(get(handles.pass1_size,'string'))/2;
	x1=[centre(2)-intarea1 centre(2)+intarea1 centre(2)+intarea1 centre(2)-intarea1 centre(2)-intarea1];
	y1=[centre(1)-intarea1 centre(1)-intarea1 centre(1)+intarea1 centre(1)+intarea1 centre(1)-intarea1];
	hold(target_axis,'on')
	plot(target_axis,x1,y1,'c-', 'linewidth', 1, 'linestyle', ':','tag','intareadispl');
	if get(handles.algorithm_selection ,'value')==1 || get(handles.algorithm_selection ,'value')==2 || get(handles.algorithm_selection ,'value')==5
		text(target_axis,x1(1),y1(1), ['pass 1'],'color','c','fontsize',8,'tag','intareadispl','HorizontalAlignment','right','verticalalignment','bottom')
		if get(handles.pass2_enable,'value')==1
			intarea2=str2double(get(handles.pass2_size,'string'))/2;
			x2=[centre(2)-intarea2 centre(2)+intarea2 centre(2)+intarea2 centre(2)-intarea2 centre(2)-intarea2];
			y2=[centre(1)-intarea2 centre(1)-intarea2 centre(1)+intarea2 centre(1)+intarea2 centre(1)-intarea2];
			plot(target_axis,x2,y2,'y-', 'linewidth', 1, 'linestyle', ':','tag','intareadispl');
			text(target_axis,x2(2),y2(1), ['pass 2'],'color','y','fontsize',8,'tag','intareadispl','HorizontalAlignment','left','verticalalignment','bottom')
		end
		if get(handles.pass3_enable,'value')==1
			intarea3=str2double(get(handles.pass3_size,'string'))/2;
			x3=[centre(2)-intarea3 centre(2)+intarea3 centre(2)+intarea3 centre(2)-intarea3 centre(2)-intarea3];
			y3=[centre(1)-intarea3 centre(1)-intarea3 centre(1)+intarea3 centre(1)+intarea3 centre(1)-intarea3];
			plot(target_axis,x3,y3,'g-', 'linewidth', 1, 'linestyle', ':','tag','intareadispl');
			text(target_axis,x3(2),y3(3), ['pass 3'],'color','g','fontsize',8,'tag','intareadispl','HorizontalAlignment','left','verticalalignment','top')
		end
		if get(handles.pass4_enable,'value')==1
			intarea4=str2double(get(handles.pass4_size,'string'))/2;
			x4=[centre(2)-intarea4 centre(2)+intarea4 centre(2)+intarea4 centre(2)-intarea4 centre(2)-intarea4];
			y4=[centre(1)-intarea4 centre(1)-intarea4 centre(1)+intarea4 centre(1)+intarea4 centre(1)-intarea4];
			plot(target_axis,x4,y4,'r-', 'linewidth', 1, 'linestyle', ':','tag','intareadispl');
			text(target_axis,x4(1),y4(3), ['pass 4'],'color','r','fontsize',8,'tag','intareadispl','HorizontalAlignment','right','verticalalignment','top')
		end
	end
	hold(target_axis,'off')
	%check if step is ok
	if step/(intarea1*2) < 0.25
		text (target_axis,centre(2),centre(1)/2,'Warning: Step of pass 1 is very small.','color','r','tag','intareadispl','HorizontalAlignment','center','verticalalignment','top','Fontsize',10,'Backgroundcolor','k')
	end
	%check if int area sizes are decreasing
	sizeerror=0;
	try
		if intarea4 > intarea3 || intarea4 > intarea2 || intarea4 > intarea1
			sizeerror=1;
		end
	catch
	end
	try
		if intarea3 > intarea2 || intarea3 > intarea1
			sizeerror=1;
		end
	catch
	end
	try
		if intarea2 > intarea1
			sizeerror=1;
		end
	catch
	end
	if sizeerror == 1
		text (target_axis,centre(2),centre(1)*4/3,['Warning: Interrogation area sizes should be' sprintf('\n') 'gradually decreasing from pass 1 to pass 4.'],'color','r','tag','intareadispl','HorizontalAlignment','center','verticalalignment','top','Fontsize',10,'Backgroundcolor','k') %#ok<*SPRINTFN>
		sizeerror=0;
	end

	roirect=gui.retr('roirect');

	if isempty(roirect) == 0 %roi eingeschaltet
		roirect=gui.retr('roirect');
		minisize=min([roirect(3) roirect(4)]);
	else
		minisize=min([size_img(1) size_img(2)]);
	end

	if intarea1*2 *2 > minisize
		text (target_axis,centre(2),centre(1)*5/3,['Warning: Interrogation area of pass 1 is most likely too big.'],'color','r','tag','intareadispl','HorizontalAlignment','center','verticalalignment','top','Fontsize',10,'Backgroundcolor','k')
	end
else
	delete(findobj(target_axis,'tag','intareadispl'))
end