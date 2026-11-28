function toolsavailable(inpt,busy_msg,waits_for_user)
%0: disable all tools
%1: re-enable tools that were previously also enabled
%busy_msg (optional, with 0): text in a status strip at the bottom of the image display (gui.busy_hint)
%waits_for_user (optional, with 0): true when PIVlab waits for the user, e.g. in a file dialog or (idle)
%   until the user removes an image: no elapsed time and no busy mouse pointer. Otherwise a watchdog
%   offers to unlock the controls when the task ended without gui.toolsavailable(1), e.g. after an
%   error (gui.busy_watchdog).
hgui=getappdata(0,'hgui');
handles=gui.gethand;
pivlab_axis=gui.retr('pivlab_axis');
if inpt==0
	if get(handles.zoomon,'Value')==1
		set(handles.zoomon,'Value',0);
		gui.zoomon_Callback(handles.zoomon)
	end
	if get(handles.panon,'Value')==1
		set(handles.panon,'Value',0);
		gui.panon_Callback(handles.panon)
	end
end

% status strip and watchdog of a previous call are removed (before the controls are collected below)
busy_figs=gui.busy_figures; % PIVlab window and second monitor display
for i=1:numel(busy_figs)
	delete(findobj(busy_figs(i),'Tag','busyhint'));
end
delete(findobj(pivlab_axis,'tag','busyhint'));
gui.put('busy_until_image',[]); % see gui.busy_hint_until_image
watchdog=timerfindall('Tag','PIVlab_busy_watchdog');
if ~isempty(watchdog)
	stop(watchdog);
	delete(watchdog);
end

elementsOfCrime=findobj(hgui, 'type', 'uicontrol');
% menu bar with all its entries (hidden handles, see gui.generateMenu); not the context menus
menu_items=findall(findall(hgui,'-depth',1,'Type','uimenu'),'Type','uimenu');
if inpt==0
	gui.put('tools_locked',1); % PIVlab is busy or waits for the user: the controls are not built again meanwhile (gui.theme_changed)
	% remember which controls were disabled before (by handle: controls may be created or
	% deleted while PIVlab is busy). Only kept in memory, never saved in a session.
	was_disabled=false(numel(elementsOfCrime),1);
	for i=1:numel(elementsOfCrime)
		was_disabled(i)=strcmp(elementsOfCrime(i).Enable,'off');
	end
	gui.put('disabled_while_busy', elementsOfCrime(was_disabled));
	set(elementsOfCrime, 'enable', 'off');
	disable_menus(menu_items);
	if ~exist('waits_for_user','var')
		waits_for_user=false;
	end
	if waits_for_user
		gui.put('busy_since',[]); % no elapsed time in the status strip
	else
		gui.put('busy_since',tic);
	end
	if exist('busy_msg','var') && ~isempty(busy_msg)
		gui.busy_hint(busy_msg);
		if ~waits_for_user
			% busy mouse pointer (only with a message: the drawing tools lock the controls without one)
			set(busy_figs,'Pointer','watch');
		end
	end
	if ~waits_for_user
		watchdog=timer('Tag','PIVlab_busy_watchdog','ObjectVisibility','off','ExecutionMode','fixedSpacing', ...
			'Period',1,'BusyMode','drop','UserData',0,'TimerFcn',@gui.busy_watchdog);
		start(watchdog);
	end
else
	gui.put('busy_since',[]);
	for i=1:numel(busy_figs)
		if strcmp(get(busy_figs(i),'Pointer'),'watch')
			set(busy_figs(i),'Pointer','arrow');
		end
	end
	set(elementsOfCrime, 'enable', 'on');
	disabled_while_busy=gui.retr('disabled_while_busy');
	if ~isempty(disabled_while_busy)
		set(disabled_while_busy(isvalid(disabled_while_busy)), 'enable', 'off');
	end
	enable_menus(menu_items);
	gui.update_calibration_buttons(handles); % calibration data may have been made while busy
end
set(handles.progress, 'enable', 'on');
set(handles.overall, 'enable', 'on');
set(handles.totaltime, 'enable', 'on');
set(handles.messagetext, 'enable', 'on');
if inpt~=0
	%only now: setting Enable above lets callbacks run, and the theme follow (gui.theme_changed) builds the
	%controls again as soon as tools_locked is 0 - the handles of this function would then be deleted
	gui.put('tools_locked',0);
end

function disable_menus(menu_items)
% only enabled entries are disabled and marked (on the menu itself: the reset of PIVlab replaces the
% data of the window, not the menus). A second call while busy keeps the marks.
for i=1:numel(menu_items)
	if strcmp(menu_items(i).Enable,'on')
		menu_items(i).Enable='off';
		setappdata(menu_items(i),'disabled_while_busy',true);
	end
end

function enable_menus(menu_items)
% only the entries disabled by disable_menus are enabled again (Visible, e.g. Basic mode, is not touched)
for i=1:numel(menu_items)
	if isappdata(menu_items(i),'disabled_while_busy')
		menu_items(i).Enable='on';
		rmappdata(menu_items(i),'disabled_while_busy');
	end
end
