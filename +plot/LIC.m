function out=LIC(vx,vy)
handles=gui.gethand;
LICreso=round(get (handles.licres, 'value')*10)/10;
pivlab_axis=gui.retr('pivlab_axis');
plot.overlay_text(pivlab_axis,'waitplease',{'Please wait. LIC in progress...','If this message stays here for > 20 s,','check the command window of MATLAB.','The function might need to be compiled first.'},'centre','normal');
drawnow;
iterations=2;
old_units=get(pivlab_axis,'Units');
set(pivlab_axis,'Units','Pixels');
axessize=get(pivlab_axis,'position');
set(pivlab_axis,'Units',old_units);
axessize=axessize(3:4);
%was ist größer, x oder y. dann entsprechend die x oder y größe der axes nehemn
xextend=size(vx,2);
yextend=size(vx,1);
if yextend<xextend
	scalefactor=axessize(1)/xextend;
else
	scalefactor=axessize(2)/yextend;
end

% Making LIC Image (shared with the command-line API, plot.LIC_core)
try
	out=plot.LIC_core(vx,vy,scalefactor*LICreso,iterations);
	delete(findobj('tag', 'waitplease'));
catch
gui.custom_msgbox('error',getappdata(0,'hgui'),'Error',['Could not run the LIC tool.' sprintf('\n') 'Probably the tool is not compiled correctly.' sprintf('\n')  'Please execute the following command in Matlab:' sprintf('\n') sprintf('\n') '     mex +plot\fastLICFunction.c     ' sprintf('\n') sprintf('\n') 'Then try again.'],'modal');
	out=zeros(size(vx));
end
