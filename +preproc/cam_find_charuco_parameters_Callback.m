function [outputArg1,outputArg2] = cam_find_charuco_parameters_Callback(~,~,~)
%% first try to detect QR code. If not successful, try to detect charuco board itself. But this seems difficult and fails if not perfect image quality.
warning off 'vision:calibrate:boardShouldBeAsymmetric'
handles=gui.gethand;
[filename,location]=uigetfile(...
    {'*.bmp;*.tif;*.tiff;*.jpg;*.png','Image files';
    '*.bmp','Bitmaps'; ...
    '*.tif;*.tiff','TIF'; ...
    '*.jpg','JPEG'; ...
    '*.png','PNG'; ...
    '*.*',  'All Files'}...
    ,"MultiSelect","off",'Select images of the calibration target',[preproc.calibration_dialog_folder('lens') filesep]);
if ~isequal(filename,0)
    tmp_img=imread(fullfile(location,filename));
    tmp_img2=mat2gray(tmp_img(:,:,1));
    tmp_img2=histeq(tmp_img2);
    tmp_img=imadjust(tmp_img(:,:,1));

    %% QR detection
    [detectionOK, markerFamily, originCheckerColor,patternDims,checkerSize,markerSize,~] = preproc.cam_get_charuco_info_from_QRcode (tmp_img);
    if detectionOK
        if strcmp(originCheckerColor,'Black')
            handles.calib_origincolor.Value = 1;
        elseif strcmp(originCheckerColor,'White')
            handles.calib_origincolor.Value = 2;
        end
        handles.calib_rows.String = num2str(patternDims(1));
        handles.calib_columns.String = num2str(patternDims(2));
        if strcmp(markerFamily,'DICT_4X4_1000')
            handles.calib_boardtype.Value = 1;
        end
        handles.calib_checkersize.String = num2str(checkerSize);
        handles.calib_markersize.String = num2str(markerSize);
        qr_params.markerFamily=markerFamily;
        qr_params.originCheckerColor=originCheckerColor;
        qr_params.patternDims=patternDims;
        qr_params.checkerSize=checkerSize;
        qr_params.markerSize=markerSize;
        qr_params.time=datetime('now');
        gui.put('charuco_qr_params',qr_params); %board parameters now come from a QR code
        gui.custom_msgbox('msg',getappdata(0,'hgui'),'Results from QR code',['Origin checker color: ' originCheckerColor newline 'Marker family: ' markerFamily newline 'Rows: ' int2str(patternDims(1)) newline 'Columns: ' int2str(patternDims(2)) newline 'Checker Size: ' int2str(checkerSize) newline 'Marker Size: ' int2str(markerSize)],'modal','OK','OK');
        return
	else
		disp('No QR code found, trying ChAruco Markers...')
    end

    [ids,locs,detectedFamily] = readArucoMarker(tmp_img);

    [imagePointsA,boardSizeA] = detectCheckerboardPoints(tmp_img,'HighDistortion',false);
    [imagePointsB,boardSizeB] = detectCheckerboardPoints(tmp_img2,'HighDistortion',false);


    diff_A=abs(size(ids,2) - size(imagePointsA,1)/2);
    diff_B=abs(size(ids,2) - size(imagePointsB,1)/2);

    if diff_A <= diff_B
        imagePoints=imagePointsA;
        boardSize=boardSizeA;
    else
        imagePoints=imagePointsB;
        boardSize=boardSizeB;
    end
    if isempty(imagePoints)
        gui.custom_msgbox('error',getappdata(0,'hgui'),'Error','Could not estimate parameters','modal');
        return
    end

    imshow(tmp_img2);
    hold on
    scatter(imagePoints(:,1),imagePoints(:,2),150,'rx','LineWidth',2)
    hold off


    [u, ~, idx] = unique(detectedFamily, 'stable');
    counts = accumarray(idx, 1);
    [~, iMax] = max(counts);
    mostCommonFamily = u(iMax);

    % origin checker colour: the one with more board corners found (also a board seen from behind)
    n_black = 0;
    n_white = 0;
    try
        imagePoints_black = preproc.cam_detect_charuco(tmp_img,boardSize,mostCommonFamily,10,7,'Black');
        n_black = nnz(~isnan(imagePoints_black(:,1)));
    catch
    end
    try
        imagePoints_white = preproc.cam_detect_charuco(tmp_img,boardSize,mostCommonFamily,10,7,'White');
        n_white = nnz(~isnan(imagePoints_white(:,1)));
    catch
    end
    OriginCheckerColor = 'Black';
    if n_white > n_black
        OriginCheckerColor = 'White';
    end

    gui.custom_msgbox('msg',getappdata(0,'hgui'),'Results (may be inaccurate)',['Origin checker color: ' OriginCheckerColor  'Marker family: ' mostCommonFamily  'Rows: ' int2str(boardSize(1))  'Columns: ' int2str(boardSize(2)) ],'modal','OK','OK');

    if strcmpi('DICT_4X4_1000',mostCommonFamily)
        handles.calib_boardtype.Value = 1;
    else
        %other marker families are not supported.
    end

    if strcmpi('Black',OriginCheckerColor)
        handles.calib_origincolor.Value=1;
    else
        handles.calib_origincolor.Value=2;
    end
    handles.calib_rows.String=int2str(boardSize(1));
    handles.calib_columns.String=int2str(boardSize(2));
    gui.put('charuco_qr_params',[]); %board parameters are guessed, not from a QR code
end
