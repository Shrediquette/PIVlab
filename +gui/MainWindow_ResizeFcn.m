function MainWindow_ResizeFcn(hObject, ~)
handles=guihandles(hObject);
originalunits=get(hObject,'units');
set(hObject,'Units','Characters');
Figure_Size = get(hObject, 'Position');
set(hObject,'Units',originalunits);
margin=1.5;
panelwidth=gui.retr('panelwidth');
%panelwidth=37;
%panelheighttools=12;
panelheighttools=gui.retr('panelheighttools');
panelheightpanels=gui.retr('panelheightpanels');
%panelheightpanels=35;
quickwidth=gui.retr('quickwidth');
quickheight=gui.retr('quickheight');
%coordinate system starts lower left
try
	colorbarpos=get(handles.colorbarpos,'value');
catch
	colorbarpos=1;
end
% When the second monitor is active the colorbar lives there, not on the
% main window. Force no-colorbar margins so the main-window axis (which
% just shows the logo) is never unnecessarily shrunk.
if ~isempty(gui.retr('second_monitor_axis'))
	colorbarpos = 1;
end
posichoice = {'None'};
if colorbarpos~=1
	posichoice = get(handles.colorbarpos,'String');
	posichoice = posichoice(colorbarpos);
elseif isequal(gui.retr('stereo_colorbar_room'), true) % set by stereo.draw_disparity
	% Stereo-PIV panel: a colour map of stereo.draw_disparity has its colour bar right of the image
	% also when the plot settings have none
	posichoice = {'EastOutside'};
end

width_reduct=0;x_shift=0;
height_reduct=0;y_shift=0;
if strcmp(posichoice{1},'EastOutside')
	width_reduct=30;x_shift=0;
	height_reduct=0;y_shift=0;
end
if strcmp(posichoice{1},'WestOutside')
	width_reduct=30;x_shift=30;
	height_reduct=0;y_shift=0;
end
if strcmp(posichoice{1},'NorthOutside')
	width_reduct=12;x_shift=6;
	height_reduct=5;y_shift=0;
end
if strcmp(posichoice{1},'SouthOutside')
	width_reduct=12;x_shift=6;
	height_reduct=5;y_shift=6;
end
% When second monitor is active, resize the main-window axis (original),
% not the redirected second-monitor axis.
original_axis = gui.retr('original_pivlab_axis');
if ~isempty(original_axis) && isvalid(original_axis)
	target_axis = original_axis;
else
	target_axis = gui.retr('pivlab_axis');
end
if (panelheighttools+panelheightpanels+margin*0.25+margin*0.25+quickheight*2 ) <= Figure_Size(4)
	%panels + tools DO fit vertically
	try
		set (findobj('-regexp','Tag','multip'), 'position', [0+margin*0.5 Figure_Size(4)-panelheightpanels-margin*0.25 panelwidth panelheightpanels]);
		set (handles.tools, 'position', [0+margin*0.5 0+margin*0.5 panelwidth panelheighttools]);
		set (target_axis, 'position', [x_shift+panelwidth+margin   y_shift+margin  Figure_Size(3)-panelwidth-margin-width_reduct   Figure_Size(4)-quickheight-height_reduct]);
		set (handles.quick,'Visible','on');
		set (handles.quick, 'position',[0+margin*0.5 0+margin*0.5+panelheighttools+quickheight quickwidth quickheight])
		set (handles.toolprogress,'Visible','on');
		set (handles.toolprogress, 'position',[0+margin*0.5 0+margin*0.5+panelheighttools quickwidth quickheight])
	catch ME
		disp('PIVLAB: Unexpected figure resize behaviour. Please report this issue here:')
		disp('https://groups.google.com/forum/#!forum/pivlab ')
		disp(ME)
	end
else
	%panels + tools DO NOT fit vertically
	%--> put them side by side
	%first: disable quickaccess
	%then put them side by side
	if (panelheighttools+panelheightpanels+margin*0.25+margin*0.25+quickheight ) <= Figure_Size(4)
		set (handles.quick,'Visible','off');
		try
			set (findobj('-regexp','Tag','multip'), 'position', [0+margin*0.5 Figure_Size(4)-panelheightpanels-margin*0.25 panelwidth panelheightpanels]);
			set (handles.tools, 'position', [0+margin*0.5 0+margin*0.5 panelwidth panelheighttools]);
			set(handles.quick, 'position',[0+margin*0.5  0+margin*0.5+panelheighttools+quickheight quickwidth quickheight])
			set (handles.toolprogress, 'position',[0+margin*0.5 0+margin*0.5+panelheighttools quickwidth quickheight])
			set (target_axis, 'position', [x_shift+panelwidth+margin   y_shift+margin  Figure_Size(3)-panelwidth-margin-width_reduct   Figure_Size(4)-quickheight-height_reduct]);
		catch ME
			disp('PIVLAB: Unexpected figure resize behaviour. Please report this issue here:')
			disp('https://groups.google.com/forum/#!forum/pivlab ')
			disp(ME)
		end
	else
		try
			set (findobj('-regexp','Tag','multip'), 'position', [0+margin*0.5 Figure_Size(4)-panelheightpanels-margin*0.25 panelwidth panelheightpanels]);
			set (handles.tools, 'position', [0+margin*0.5+panelwidth+margin 0+margin*0.5 panelwidth panelheighttools]);
			set(handles.quick, 'position',[0+margin*0.5+panelwidth+margin  0+margin*0.5+panelheighttools+quickheight quickwidth quickheight])
			set (handles.toolprogress, 'position',[0+margin*0.5+panelwidth+margin 0+margin*0.5+panelheighttools quickwidth quickheight])
			set (target_axis, 'position', [x_shift+margin+panelwidth+margin+panelwidth y_shift+margin Figure_Size(3)-panelwidth-panelwidth-margin-margin-width_reduct Figure_Size(4)-margin-quickheight-height_reduct]);
		catch ME
			disp('PIVLAB: Unexpected figure resize behaviour. Please report this issue here:')
			disp('https://groups.google.com/forum/#!forum/pivlab ')
			disp(ME)
		end
	end
end
plot.overlay_layout(target_axis)