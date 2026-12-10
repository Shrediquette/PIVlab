function PIVlab_capture_charuco_detector(img,figure_handle,~,x_offset,camera)
%x_offset, camera (optional): stereo acquisition, image of camera 1 or 2 side by side in the PIVlab axis
%(camera 2 starts at x = x_offset+1). With both cameras shown: markers only (stereo_detection below). With one
%camera shown (CAM button, acquisition.camera_view): the full detection for this camera (QR code, pose, automatic
%snapshots of this camera), like with a single camera.
%Speed: the markers are detected in a reduced image (detection_step); the QR code is read in the full image.
if nargin < 4
	x_offset=0;
	camera=0;
elseif acquisition.camera_view() ~= camera
	stereo_detection(img,figure_handle,x_offset,camera);
	return
else
	switch_camera_state(camera); %positions of the automatic snapshots etc. per camera
end
handles=gui.gethand;
calibration_demo_mode = gui.retr('calibration_demo_mode');
if isempty(calibration_demo_mode)
    calibration_demo_mode=0;
end
img_original=img;
[img, step] = live_image(img_original, camera, 1 + (calibration_demo_mode == 1));
if calibration_demo_mode
    img=adapthisteq(img);
    %img(img> 0.5)=1;
    %img(img<= 0.5)=0;
else
   
end
[ids,locs,mirrored] = read_markers(img,camera,handles); %also a board seen from behind (mirrored)
locs=(locs-1)*step+1; %pixel coordinates of the full image
remember_marker_size(locs, camera); %next detection_step
ids=ids';
clear_labels(figure_handle,camera); %labels of the last update; also those of both cameras (CAM 1+2) drawn just before the CAM button was pressed
draw_qr_status(figure_handle,calibration_demo_mode);
status_lines = {'Markers: 0 %'};
marker_locs = [];
qr_loc = []; %finder patterns of the QR code, when read

if ~isempty(locs) && size(locs,3) == size(ids,1)
    id_thresh = mean(ids,'omitnan')+2*std(ids,'omitnan');
    ids(ids>id_thresh) = nan;
	locs(:,:,isnan(ids))=[];
	ids(isnan(ids))=[];
	numMarkers = numel(ids);
	marker_locs = locs;
	% the QR code is in the centre of the board (preproc.cam_board_layout); first in the camera image
	% (reading it in the reduced image fails for small QR codes), then in the reduced, stretched image
	[detectionOK, qr_markerFamily, qr_originCheckerColor,qr_patternDims,qr_checkerSize,qr_markerSize,loc] = preproc.cam_get_charuco_info_from_QRcode (stretched_uint8(img_original));
	if ~detectionOK
		[detectionOK, qr_markerFamily, qr_originCheckerColor,qr_patternDims,qr_checkerSize,qr_markerSize,loc] = preproc.cam_get_charuco_info_from_QRcode (uint8(mat2gray(img)*255));
		if step > 1 && ~isempty(loc)
			loc = (loc - 1) * step + 1; % reduced image: back to full resolution
		end
	end
	if detectionOK
		qr_loc = loc;
	end
	if detectionOK && ~isempty(qr_patternDims(1)) && ~isempty(qr_patternDims(2)) % if QR code detected: fill GUI with the detected values
		handles.calib_rows.String = num2str(qr_patternDims(1));
		handles.calib_columns.String = num2str(qr_patternDims(2));
		if strcmpi (qr_originCheckerColor,'Black')
			handles.calib_origincolor.Value = 1;
		else
			handles.calib_origincolor.Value = 2;
		end
		if strcmp (qr_markerFamily,'DICT_4X4_1000')
			handles.calib_boardtype.Value = 1; %no alternative
		end
		handles.calib_checkersize.String = num2str(qr_checkerSize);
		handles.calib_markersize.String= num2str(qr_markerSize);
		patternDims(1)=qr_patternDims(1);
		patternDims(2)=qr_patternDims(2);
		markerFamily=qr_markerFamily;
		originCheckerColor=qr_originCheckerColor;
		checkerSize=qr_checkerSize;
		markerSize=qr_markerSize;
		%remember that the board parameters came from a QR code (persistent status display)
		qr_params.markerFamily=qr_markerFamily;
		qr_params.originCheckerColor=qr_originCheckerColor;
		qr_params.patternDims=qr_patternDims;
		qr_params.checkerSize=qr_checkerSize;
		qr_params.markerSize=qr_markerSize;
		qr_params.time=datetime('now');
		gui.put('charuco_qr_params',qr_params);
		draw_qr_status(figure_handle,calibration_demo_mode); %with the new values
	else
		patternDims = [str2double(handles.calib_rows.String),str2double(handles.calib_columns.String)];
		if contains(handles.calib_boardtype.String{handles.calib_boardtype.Value}, 'DICT_4X4_1000')
			markerFamily = 'DICT_4X4_1000';
		else
			markerFamily = 'DICT_4X4_1000'; % no alternative
			disp('unsupported marker family')
		end
		originCheckerColor = handles.calib_origincolor.String{handles.calib_origincolor.Value};
		checkerSize=str2double(handles.calib_checkersize.String);
		markerSize=str2double(handles.calib_markersize.String);
	end
	percentage_detected=acquisition.calib_overlay('marker_percentage',numMarkers,patternDims);
	board.patternDims = patternDims;
	board.markerFamily = markerFamily;
	board.checkerSize = checkerSize;
	board.markerSize = markerSize;
	board.originCheckerColor = originCheckerColor;
	cameraParams = camera_params(camera); %lens calibration: exact tilt of the board, camera pose display
	orientation_message = '';
	if percentage_detected <= 33
		capture_lines = [{'Not enough markers', ' '}, acquisition.calib_view_set('status', capture_state(img_original))];
	else
		[capture_lines, imagePoints1] = auto_capture(img_original,img,step,board,mirrored,camera,cameraParams,calibration_demo_mode,figure_handle,x_offset);
		%camera pose (yaw / pitch / roll) for the display
		if isempty(cameraParams)
			orientation_message='Perform camera calibration to display yaw / pitch / roll angle of camera';
		elseif ~isempty(imagePoints1)
			flip_xy = [handles.x_axis_direction.Value == 2, handles.y_axis_direction.Value == 2]; % axis directions as set for the PIV data (calibration panel)
			[orientation_message, pose_ok] = acquisition.charuco_pose(imagePoints1, patternDims, checkerSize, mirrored, cameraParams.Intrinsics, flip_xy);
			if ~pose_ok
				draw_overlays(figure_handle,camera,x_offset,size(img_original),marker_locs,qr_loc,{['Markers: ' num2str(percentage_detected) ' %']},calibration_demo_mode);
				return
			end
		end
	end
	%status block in the top left corner of the camera image (not on the board: it would hide markers)
	status_lines = {['Markers: ' num2str(percentage_detected) ' %']};
	if percentage_detected >= 3
		status_lines = [status_lines, capture_lines];
		if mirrored
			status_lines{end+1} = 'Board seen from behind';
		end
		if ~isempty(orientation_message)
			status_lines = [status_lines, strsplit(orientation_message, newline)];
		end
		if calibration_demo_mode
			text (figure_handle,x_offset+50,50,'Demonstration of the new camera calibration feature with automatic image capture and pose estimation.','tag','charucolabel','Color','k','FontSize',16,'FontWeight','bold')
		end
	end
end
draw_overlays(figure_handle,camera,x_offset,size(img_original),marker_locs,qr_loc,status_lines,calibration_demo_mode);

function [lines, points] = auto_capture(img_original,img,step,board,mirrored,camera,cameraParams,calibration_demo_mode,figure_handle,x_offset)
%Automatic capture of calibration images (dev_notes/charuco_auto_capture.md). The frame is saved when
%- the board pose differs from the views taken so far: tilt, position, distance (acquisition.calib_view_set), and
%- the frame is sharp enough for the corner detection of the calibration, measured in this frame: width of the
%  checker edges (acquisition.calib_edge_width) and noise of the corners as the calibration finds them
%  (acquisition.calib_corner_noise). Blur from motion and from defocus are both seen; no reference image needed.
%lines: status lines (view, sharpness, views taken, what to do next)
%points: corners in full resolution pixels (found in the reduced image img), for the camera pose display
state = capture_state(img_original);
view_line = 'No board corners';
sharp_line = ' '; %keeps its line: the lines below do not jump
points = preproc.cam_detect_charuco(img,board.patternDims,board.markerFamily,board.checkerSize,board.markerSize,board.originCheckerColor,mirrored,true);
if ~isempty(points)
	points = (points-1)*step+1; %reduced image -> full resolution
	view = board_view(points,board,state,cameraParams);
	state = acquisition.calib_view_set('add_focal', state, view);
	[is_new, view_line] = acquisition.calib_view_set('is_new', state, view, calibration_demo_mode == 1);
	if is_new
		[sharp, sharp_line] = sharp_enough(img_original,points,board,mirrored,camera);
		if sharp
			if calibration_demo_mode
				demo_flash(figure_handle,x_offset,img_original);
			else
				acquisition.camera_snapshot_Callback %saves the frame that is shown, i.e. this one
			end
			state = acquisition.calib_view_set('add', state, view);
			view_line = sprintf('Image %d taken', size(state.desc,1));
		end
	end
end
gui.put('charuco_capture_state', state);
lines = [{view_line, sharp_line}, acquisition.calib_view_set('status', state)];

function state = capture_state(img_original)
%views taken so far (of the camera shown: switch_camera_state); new when the image size changed
image_size = [size(img_original,1) size(img_original,2)];
state = gui.retr('charuco_capture_state');
if isempty(state) || ~isequal(state.image_size, image_size)
	state = acquisition.calib_view_set('init', image_size);
end

function view = board_view(points,board,state,cameraParams)
%pose of the board (acquisition.calib_view): with a lens calibration from its camera matrix and undistorted
%corners, otherwise with the focal length estimated from the views seen so far
if isempty(cameraParams)
	K = acquisition.calib_view_set('camera_matrix', state);
else
	K = cameraParams.Intrinsics.K;
	valid = all(~isnan(points),2);
	if any(valid)
		points(valid,:) = undistortPoints(points(valid,:),cameraParams.Intrinsics);
	end
end
view = acquisition.calib_view(points,preproc.cam_board_corners(board.patternDims,board.checkerSize),state.image_size,K);

function [ok, line] = sharp_enough(img_original,points,board,mirrored,camera)
%Limits (synthetic boards, dev_notes/charuco_auto_capture.md), in pixels of the image in which the calibration
%finds the corners (preproc.cam_detect_charuco reduces images with large markers by the factor s):
%- edge width <= 1.5 px: the corner detection fails at about 4 px; with wide-angle lenses blur shifts the corners
%  smoothly (0.15 px at 1.5 px blur), which the corner noise cannot show
%- corner noise <= 0.15 px (sharp images of a strongly distorted wide-angle lens: 0.09 px)
ok = false;
marker_sizes = gui.retr('charuco_marker_size'); %remember_marker_size: of this frame
marker_px = marker_sizes(camera+1);
s = preproc.cam_charuco_scale(img_original, marker_px);
edge_limit = 1.5 / s;
noise_limit = 0.15 / s;
ew = acquisition.calib_edge_width(img_original,points,board.patternDims,board.markerSize/board.checkerSize);
if isnan(ew.p80)
	line = 'Sharpness: no checker edges measured';
	return
end
if ew.p80 > edge_limit
	line = sprintf('Blurred: edge width %.1f px (max. %.1f)', ew.p80, edge_limit);
	return
end
%the corners as the calibration will find them (full image, same function, same scale s)
full_points = preproc.cam_detect_charuco(img_original,board.patternDims,board.markerFamily,board.checkerSize,board.markerSize,board.originCheckerColor,mirrored,false,marker_px);
if isempty(full_points)
	line = 'Sharpness: no corners found in the full image';
	return
end
cn = acquisition.calib_corner_noise(full_points,board.patternDims);
if ~isnan(cn.sigma) && cn.sigma > noise_limit
	line = sprintf('Corners imprecise: %.2f px (max. %.2f)', cn.sigma, noise_limit);
	return
end
ok = true;
if isnan(cn.sigma) %small board or few corners: no 5 x 5 neighbourhood, edge width only
	line = sprintf('Sharp: edge width %.1f px', ew.p80);
else
	line = sprintf('Sharp: edge width %.1f px, corner noise %.2f px', ew.p80, cn.sigma);
end

function demo_flash(figure_handle,x_offset,img_original)
%demo mode: no image is saved, the snapshot is only shown
demotxt=text(x_offset+size(img_original,2)/2,size(img_original,1)/6*5,'SNAPSHOT!','tag','demolabel','Color','y','Backgroundcolor','k','FontSize',70,'FontWeight','bold','HorizontalAlignment','center','VerticalAlignment','top','Parent',figure_handle);
pause(0.1)
demotxt.Color='r';
pause(0.1)
demotxt.Color='y';
pause(0.1)
demotxt.Color='r';
pause(0.1)
delete(findobj('tag','demolabel'));

function draw_overlays(figure_handle,camera,x_offset,image_size,marker_locs,qr_loc,status_lines,calibration_demo_mode)
%detected markers, QR code and status block of the full detection (one camera)
style = acquisition.calib_overlay('style',overlay_mode(calibration_demo_mode));
acquisition.calib_overlay('markers',figure_handle,camera,x_offset,marker_locs,style.markers);
acquisition.calib_overlay('qr_box',figure_handle,camera,x_offset,qr_loc,style.qr_box);
acquisition.calib_overlay('status',figure_handle,camera,x_offset,image_size,status_lines,style.status,style.y_fraction);

function mode = overlay_mode(calibration_demo_mode)
%style of the overlay of the full detection (acquisition.calib_overlay)
mode = 'single';
if calibration_demo_mode
	mode = 'demo';
end

function stereo_detection(img,figure_handle,x_offset,camera)
%Stereo acquisition, both cameras shown: the markers of the board in the light sheet that one of the two cameras
%sees, so that the board can be placed where both cameras see it, and the QR code (board parameters). No automatic
%snapshots and no camera pose: with one camera shown (CAM button), the full detection runs for it.
img_original=img;
[img, step] = live_image(img_original, camera, 1);
handles=gui.gethand;
[ids,locs] = read_markers(img,camera,handles); %also a board seen from behind (mirrored)
locs=(locs-1)*step+1; %pixel coordinates of the full image
remember_marker_size(locs, camera);
delete(findobj(figure_handle,'tag','charucolabel')); %labels of the full detection (CAM 1 / CAM 2 shown before)
draw_qr_status(figure_handle,0);
[qr_ok,~,~,~,~,~,qr_loc] = stereo_qr(img_original); %full resolution: small QR codes
if ~qr_ok
	qr_loc = [];
end
style = acquisition.calib_overlay('style','stereo'); %thinner than with one camera: two images share the display
acquisition.calib_overlay('qr_box',figure_handle,camera,x_offset,qr_loc,style.qr_box);
ids=ids(:);
if isempty(locs) || size(locs,3) ~= numel(ids)
	store_markers(camera,[],[],size(img_original)); %acquisition.draw_camera_overlap
	acquisition.calib_overlay('markers',figure_handle,camera,x_offset,[],style.markers);
	acquisition.calib_overlay('status',figure_handle,camera,x_offset,size(img_original),{'Markers: 0 %'},style.status,style.y_fraction);
	return
end
id_thresh = mean(ids,'omitnan')+2*std(ids,'omitnan'); %wrongly decoded markers have far too high ids
locs(:,:,ids>id_thresh)=[];
ids(ids>id_thresh)=[];
store_markers(camera,ids,locs,size(img_original)); %acquisition.draw_camera_overlap: view of the other camera
patternDims = [str2double(handles.calib_rows.String),str2double(handles.calib_columns.String)];
percentage_detected=acquisition.calib_overlay('marker_percentage',numel(ids),patternDims);
acquisition.calib_overlay('markers',figure_handle,camera,x_offset,locs,style.markers);
acquisition.calib_overlay('status',figure_handle,camera,x_offset,size(img_original),{['Markers: ' num2str(percentage_detected) ' %']},style.status,style.y_fraction);

function clear_labels(figure_handle,camera)
%Full detection of one camera: removes the labels of the last update and of the other camera (both cameras were
%shown before), except the objects of this camera and the QR status that are kept and updated
keep = {sprintf('charucolabel_markers_cam%d',camera), sprintf('charucolabel_qr_cam%d',camera), ...
	sprintf('charucolabel_status_cam%d',camera), 'charucolabel_qrstatus'};
labels = findobj(figure_handle,'-regexp','tag','^charucolabel');
remove = true(numel(labels),1);
for i = 1:numel(labels)
	remove(i) = ~any(strcmp(labels(i).Tag, keep));
end
delete(labels(remove));

function store_markers(camera,ids,locs,image_size)
%markers of this camera in the current frame (full image coordinates), for the overlap of the two camera views
%(acquisition.draw_camera_overlap, called by acquisition.live_overlays after both cameras)
markers = gui.retr('charuco_live_markers');
if ~iscell(markers) || numel(markers) ~= 2
	markers = cell(1,2);
end
m.ids = ids;
m.locs = locs;
m.size = image_size(1:2);
markers{camera} = m;
gui.put('charuco_live_markers',markers);

function draw_qr_status(figure_handle,calibration_demo_mode)
%Persistent info in the top left corner: were the board parameters read from a QR code?
style = acquisition.calib_overlay('style',overlay_mode(calibration_demo_mode));
acquisition.calib_overlay('qr_status',figure_handle,gui.retr('charuco_qr_params'),style.qr_status);

function out = stretched_uint8(img)
%8 bit image stretched from its minimum to its maximum (as uint8(mat2gray(img)*255), but in integer arithmetic:
%about 7x faster for a 20 megapixel frame; min and max from every 16th pixel)
img = img(:,:,1);
sample = img(1:16:end,1:16:end);
lo = double(min(sample(:)));
hi = double(max(sample(:)));
if hi <= lo
	out = uint8(mat2gray(img)*255);
	return
end
out = imlincomb(255/(hi-lo), img, -255*lo/(hi-lo), 'uint8');

function [ids,locs,mirrored] = read_markers(img,camera,handles)
%ArUco markers in the (reduced, contrast-stretched) image. A camera behind the light sheet sees the board mirrored
%(transparent board): the markers can then only be read in the mirrored image (as
%preproc.cam_detect_charuco). Only the markers, for speed (no board corners). The orientation of the last detection of this camera is tried first; the
%other one only when less than half of the markers of the board are found.
%locs: in the coordinates of the image as given (also when mirrored)
mirrored_states = gui.retr('charuco_mirrored');
if numel(mirrored_states) < camera+1
	mirrored_states(camera+1) = 0;
end
n_markers = str2double(handles.calib_rows.String)*str2double(handles.calib_columns.String)/2;
ids = [];
locs = [];
mirrored = logical(mirrored_states(camera+1));
for t = 1:2
	try_mirrored = mirrored_states(camera+1);
	if t == 2
		try_mirrored = ~try_mirrored;
	end
	if try_mirrored
		try_img = fliplr(img);
	else
		try_img = img;
	end
	[try_ids,try_locs] = readArucoMarker(try_img,'DICT_4X4_1000','WindowSizeRange',[3 23],'MarkerSizeRange',[0.005 1],'ResolutionPerBit',16,'SquarenessTolerance',0.03); %schnellere detektierung wenn bekannt. Am besten: Erstmal so gucken welche Familie dominant. Dann zweiter durchgang mit nur dieser familie
	if numel(try_ids) > numel(ids)
		if try_mirrored
			try_locs(:,1,:) = size(img,2) + 1 - try_locs(:,1,:); %back to the coordinates of the image as given
		end
		ids = try_ids;
		locs = try_locs;
		mirrored = logical(try_mirrored);
	end
	if ~(numel(ids) < 0.5*n_markers) %also when the board size is unknown (NaN)
		break
	end
end
if ~isempty(ids)
	mirrored_states(camera+1) = mirrored; %no board in view: keep the last orientation
end
gui.put('charuco_mirrored',mirrored_states);

function step = detection_step(img, camera)
%Every step-th pixel is used for the marker detection (speed: about step^2 faster). As before, large images
%(> 20 megapixels) are halved. When the markers of the last detection of this camera were large, a coarser image
%is used, with at least 30 pixels per marker side; when no markers were found, the default again. Small markers
%are therefore detected as before.
default_step = 1;
if numel(img) > 20000000
	default_step = 2;
end
step = default_step;
sizes = gui.retr('charuco_marker_size');
if numel(sizes) >= camera+1 && sizes(camera+1) > 0
	step = max(default_step, min(4, floor(sizes(camera+1)/30)));
end

function remember_marker_size(locs, camera)
%median side length (full image pixels) of the detected markers, per camera (0 = single camera): see detection_step
sizes = gui.retr('charuco_marker_size');
if numel(sizes) < camera+1
	sizes(camera+1) = 0;
end
sizes(camera+1) = 0;
if ~isempty(locs)
	sides = sqrt(sum((locs(2,:,:)-locs(1,:,:)).^2,2));
	sizes(camera+1) = median(sides(:),'omitnan');
	if isnan(sizes(camera+1))
		sizes(camera+1) = 0;
	end
end
gui.put('charuco_marker_size',sizes);

function [img, step] = live_image(img_original, camera, min_step)
%reduced, contrast-stretched image for the live marker and corner detection (both paths). Contrast stretch as in
%the calibration (preproc.cam_detect_charuco). Not histeq: on a double image it keeps 64 grey levels (real board
%images: ~20 instead of ~275 markers found)
step = max(detection_step(img_original, camera), min_step);
img = img_original;
if size(img,3) > 1
	img = rgb2gray(img); %webcam: colour image (as in preproc.cam_detect_charuco)
end
if step > 1
	img = img(1:step:end,1:step:end);
end
img = imadjust(mat2gray(img));

function switch_camera_state(camera)
%Stereo acquisition, one camera shown: the views taken by the automatic capture belong to this camera. When the
%shown camera changes, they are stored and those of the other camera loaded.
last_camera = gui.retr('charuco_last_camera');
if isequal(last_camera, camera)
	return
end
states = gui.retr('charuco_camera_states');
if ~isstruct(states)
	states = struct();
end
if ~isempty(last_camera)
	states.(sprintf('cam%d',last_camera)) = gui.retr('charuco_capture_state');
end
field = sprintf('cam%d',camera);
value = [];
if isfield(states, field)
	value = states.(field);
end
gui.put('charuco_capture_state', value);
gui.put('charuco_camera_states', states);
gui.put('charuco_last_camera', camera);

function cameraParams = camera_params(camera)
%lens calibration of the camera: in stereo-PIV mode the one of this camera (the other camera's is stored in
%stereo_cam_state), otherwise the one in the GUI
cameraParams = gui.retr('cameraParams');
if camera > 0 && isequal(gui.retr('stereomode'),1)
	active = gui.retr('stereo_active_camera');
	if isempty(active)
		active = 1;
	end
	if camera ~= active
		cameraParams = [];
		state = gui.retr('stereo_cam_state');
		if iscell(state) && numel(state) >= camera && isfield(state{camera},'cameraParams')
			cameraParams = state{camera}.cameraParams;
		end
	end
end

function [detectionOK,markerFamily,originCheckerColor,patternDims,checkerSize,markerSize,loc] = stereo_qr(img)
%QR code in the full camera image; when found, the board parameters are put into the calibration panel (as in
%the detection of a single camera)
[detectionOK,markerFamily,originCheckerColor,patternDims,checkerSize,markerSize,loc] = preproc.cam_get_charuco_info_from_QRcode(stretched_uint8(img));
if ~detectionOK || isempty(patternDims)
	detectionOK = 0;
	return
end
handles=gui.gethand;
handles.calib_rows.String = num2str(patternDims(1));
handles.calib_columns.String = num2str(patternDims(2));
if strcmpi(originCheckerColor,'Black')
	handles.calib_origincolor.Value = 1;
else
	handles.calib_origincolor.Value = 2;
end
handles.calib_checkersize.String = num2str(checkerSize);
handles.calib_markersize.String = num2str(markerSize);
qr_params.markerFamily=markerFamily;
qr_params.originCheckerColor=originCheckerColor;
qr_params.patternDims=patternDims;
qr_params.checkerSize=checkerSize;
qr_params.markerSize=markerSize;
qr_params.time=datetime('now');
gui.put('charuco_qr_params',qr_params);

