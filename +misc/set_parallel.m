function set_parallel(on)
%SET_PARALLEL Switch parallel processing of PIVlab on or off: parallel pool, toolbar button, settings that depend on it.
hgui=getappdata(0,'hgui');
handles=gui.gethand;
load (fullfile('images','icons.mat'))
if gui.retr('darkmode')
	parallel_on=1-parallel_on+35/255;
	parallel_off=1-parallel_off+35/255;
	parallel_on(parallel_on>1)=1;
	parallel_off(parallel_off>1)=1;
end
try
	if on
		gui.put ('parallel',1);
		gui.toolsavailable(0,'Opening parallel pool...')
		pause(0.1)
		misc.pivparpool('close')
		misc.pivparpool('open')
		set(handles.toggle_parallel, 'cdata',parallel_on,'TooltipString','Parallel processing on. Click to turn off.');
	else
		gui.put ('parallel',0);
		gui.toolsavailable(0,'Closing parallel pool...')
		misc.pivparpool('close')
		set(handles.toggle_parallel, 'cdata',parallel_off,'TooltipString','Parallel processing off. Click to turn on.');
	end
	gui.toolsavailable(1);
catch ME
	gui.put ('parallel',0);
	set(handles.toggle_parallel, 'cdata',parallel_off,'enable','off', 'TooltipString','Parallel processing not avilable.');
	gui.toolsavailable(1);
	disp (ME.message)
end

if gui.retr('parallel')==0
	set (handles.text_parallelpatches,'visible','off')
	set (handles.ofv_parallelpatches,'visible','off')
	set (handles.ofv_parallelpatches,'Value',1)
else
	set (handles.text_parallelpatches,'visible','on')
	set (handles.ofv_parallelpatches,'visible','on')
	set (handles.ofv_parallelpatches,'Value',6)
end
end
