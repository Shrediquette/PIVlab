function [OutputError,frame_nr_display] = PIVlab_capture_webcam_piv_capture(img_amount,ImagePath)
OutputError=0;
hgui=getappdata(0,'hgui');
%% Prepare camera
web_cam=webcam;
%% prepare axis
A=web_cam.snapshot;
crosshair_enabled = getappdata(hgui,'crosshair_enabled');
sharpness_enabled = getappdata(hgui,'sharpness_enabled');
PIVlab_axis = gui.retr('pivlab_axis');
image_handle_webcam=imagesc(zeros(size(A,1),size(A,2)),'Parent',PIVlab_axis,[0 2^8]);
setappdata(hgui,'image_handle_webcam',image_handle_webcam);
frame_nr_display=text(PIVlab_axis,100,100,'Initializing...','Color',[1 1 0]);
colormap(ancestor(PIVlab_axis,'figure'),'default') %reset colormap steps
new_map=colormap(ancestor(PIVlab_axis,'figure'),'gray');
new_map(1:3,:)=[0 0.2 0;0 0.2 0;0 0.2 0];
new_map(end-2:end,:)=[1 0.7 0.7;1 0.7 0.7;1 0.7 0.7];
colormap(ancestor(PIVlab_axis,'figure'),new_map);axis(PIVlab_axis,'image');
set(PIVlab_axis,'ytick',[])
set(PIVlab_axis,'xtick',[])
colorbar(PIVlab_axis)

%% get images
set(frame_nr_display,'String','');
%preview(web_cam,image_handle_webcam)
caxis(PIVlab_axis,[0 2^8]); %seems to be a workaround to force preview to show full data range...
displayed_img_amount=0;
captured_amount=0;
realtime = []; %live displacement in the PIV preview ("Displacement", acquisition.realtime_piv)
while getappdata(hgui,'cancel_capture') ~=1 && captured_amount < img_amount
	do_displacement = isinf(img_amount) && isequal(getappdata(hgui,'realtime_piv_enabled'),1);
	imgA=web_cam.snapshot;
	pause(0.05)
	imgB=web_cam.snapshot;
	if do_displacement
		pause(0.01) %more updates per second; the Stop button is processed here
	else
		pause(0.2)
	end
	ima = imgA;
	image_handle_webcam.CData = imgA;
	if do_displacement
		realtime = acquisition.realtime_piv(realtime,{im2gray(imgA),im2gray(imgB)},8,true);
	elseif ~isempty(realtime)
		realtime = acquisition.realtime_piv(realtime,{},8,false); %unticked: removes the displacement display
	end
	drawnow limitrate
	if ~isinf(img_amount)
		set(frame_nr_display,'String',['Image nr.: ' int2str(round(captured_amount))]);
		imgA_path=fullfile(ImagePath,['PIVlab_' sprintf('%4.4d',captured_amount) '_A.tif']);
		imgB_path=fullfile(ImagePath,['PIVlab_' sprintf('%4.4d',captured_amount) '_B.tif']);
		imwrite(rgb2gray(imgA),imgA_path,'compression','none'); %tif file saving seems to be the fastest method for saving data...
		imwrite(rgb2gray(imgB),imgB_path,'compression','none');
	else
		set(frame_nr_display,'String','PIV preview');
	end
	%% sharpness indicator
	sharpness_enabled = getappdata(hgui,'sharpness_enabled');
	if sharpness_enabled == 1 % sharpness indicator
		[~,~] = PIVlab_capture_sharpness_indicator (ima,1);
	else
		delete(findobj('tag','sharpness_display_text'));
	end
	crosshair_enabled = getappdata(hgui,'crosshair_enabled');
	if crosshair_enabled == 1 %cross-hair
		%% cross-hair
		locations=[0.15 0.5 0.85];
		half_thickness=1;
		brightness_incr=101;
		ima_ed=ima;
		old_max=max(ima(:));
		for loca=locations
			%vertical
			ima_ed(:,round(size(ima,2)*loca)-half_thickness:round(size(ima,2)*loca)+half_thickness)=ima_ed(:,round(size(ima,2)*loca)-half_thickness:round(size(ima,2)*loca)+half_thickness)+brightness_incr;
			%horizontal
			ima_ed(round(size(ima,1)*loca)-half_thickness:round(size(ima,1)*loca)+half_thickness,:)=ima_ed(round(size(ima,1)*loca)-half_thickness:round(size(ima,1)*loca)+half_thickness,:)+brightness_incr;
		end
		ima_ed(ima_ed>old_max)=old_max;
		set(image_handle_webcam,'CData',ima_ed);
	end
	drawnow limitrate;
	if img_amount == 1
		if sum(ima(1:10,1,1)) ~=10 %check if the display was updated, if there is real camera data. I didnt find a more elegant way...
			displayed_img_amount=displayed_img_amount+1;
		end
	end
	captured_amount=captured_amount+1;
end
acquisition.realtime_piv(realtime,{},8,false); %removes the displacement display

if ~isinf(img_amount)
	set(frame_nr_display,'String','Getting image data to GUI...');
else
	set(frame_nr_display,'String','Preview stopped.');
end