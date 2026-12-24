function [xtable, ytable, utable, vtable, typevector, correlation_map] = piv_FFTensemble(opts)
%this function performs PIV ensemble correlation. Suitable for low seeding
%density (e.g. microPIV). Modification of piv_FFTmulti.
arguments
    opts.filepath                        % required — cell array of paths OR video reader object
    opts.interrogationarea               % required — interrogation window size in pixels
    opts.autolimit          = 0          % 1: intensity limits of every image from stretchlim; 0: minintens / maxintens
    opts.minintens          = 0          % fixed intensity limits (0...1), used when autolimit is 0
    opts.maxintens          = 1
    opts.framenum          = []         % default: ones(n,1), computed after knowing image count
    opts.framepart          = []         % [] = no crop; otherwise Nx2 matrix [row_start row_end] per image
    opts.video_frame_selection = []
    opts.bg_img_A           = []
    opts.bg_img_B           = []
    opts.clahe              = 1          % GUI default: CLAHE enabled
    opts.highp              = 0
    opts.intenscap          = 0
    opts.clahesize          = 64         % GUI default
    opts.highpsize          = 15         % GUI default
    opts.wienerwurst        = 0
    opts.wienerwurstsize    = 15         % GUI default
    opts.roi_inpt           = []
    opts.converted_mask     = {}
    opts.step               = []         % default: interrogationarea/2
    opts.subpixfinder       = 1
    opts.passes             = 1
    opts.int2               = []         % default: interrogationarea/2
    opts.int3               = []         % default: int2/2
    opts.int4               = []         % default: int3/2
    opts.mask_auto          = 0
    opts.imdeform           = '*linear'  % interpolation of image 2 in the window deformation, passes before the last one
    opts.imdeform_last_pass = '*spline'  % the same in the last pass (more accurate, see piv_FFTmulti)
    opts.repeat             = 0
    opts.do_pad             = 0
    opts.use_gui            = []         % [] = use the PIVlab GUI if it is open, false = never touch the GUI
    opts.cam                = []         % camera undistortion (import.cam_settings); [] = from the GUI / none
    opts.verbose            = true       % false: no progress dots in the command window (without GUI)
end
required_fields = {'filepath', 'interrogationarea'};
if ~all(isfield(opts, required_fields))
    error('piv:piv_FFTensemble:MissingRequiredInputs', ...
        'filepath and interrogationarea must be provided as name-value arguments.')
end
filepath              = opts.filepath;
interrogationarea     = opts.interrogationarea;
autolimit             = opts.autolimit;
minintens             = opts.minintens;
maxintens             = opts.maxintens;
video_frame_selection = opts.video_frame_selection;
bg_img_A              = opts.bg_img_A;
bg_img_B              = opts.bg_img_B;
clahe                 = opts.clahe;
highp                 = opts.highp;
intenscap             = opts.intenscap;
clahesize             = opts.clahesize;
highpsize             = opts.highpsize;
wienerwurst           = opts.wienerwurst;
wienerwurstsize       = opts.wienerwurstsize;
roi_inpt              = opts.roi_inpt;
converted_mask        = opts.converted_mask;
subpixfinder          = opts.subpixfinder;
passes                = opts.passes;
mask_auto             = opts.mask_auto;
imdeform              = opts.imdeform;
repeat                = opts.repeat;
do_pad                = opts.do_pad;
if isempty(opts.step)
    step = interrogationarea / 2;
else
    step = opts.step;
end
if isempty(opts.int2)
    int2 = interrogationarea / 2;
else
    int2 = opts.int2;
end
if isempty(opts.int3)
    int3 = int2 / 2;
else
    int3 = opts.int3;
end
if isempty(opts.int4)
    int4 = int3 / 2;
else
    int4 = opts.int4;
end
warning_state = warning('off','all'); % restored at the end
%% pre-processing is done in this function
result_conv_ensemble = zeros(interrogationarea,interrogationarea); % prepare empty result_conv
if isempty(video_frame_selection) %list with image files was passed
    amount_input_imgs=size(filepath,1);
else
    amount_input_imgs=numel(video_frame_selection);
end
if isempty(opts.framenum)
    framenum = ones(amount_input_imgs, 1);
else
    framenum = opts.framenum;
end
framepart = opts.framepart; % [] means no crop; otherwise Nx2 row-range matrix
total_analyses_amount=amount_input_imgs / 2 * passes;
from_total = 0;
tic
skippy=0;
cancel=0;

use_gui = opts.use_gui;
verbose = opts.verbose;
% camera undistortion / rectification (see import.cam_settings)
if ~isempty(opts.cam)
    cam = opts.cam;
elseif isempty(use_gui) || use_gui
    try
        cam = import.cam_settings(FromGUI=true);
    catch
        cam = import.cam_settings();
    end
else
    cam = import.cam_settings();
end
% stereo-PIV (cam.stereo_map): the images are read with import.read_frame, which subtracts the (raw)
% background images before the stereo transform; the subtraction further down is then skipped.
% stitched field of view (cam.fov): read with import.read_frame too (it combines both cameras)
read_via_read_frame = (isfield(cam,'stereo_map') && ~isempty(cam.stereo_map)) || fov.is_combined(cam);
stereo_bg = [];
if read_via_read_frame
    if ~isempty(bg_img_A) || ~isempty(bg_img_B)
        stereo_bg = struct('A',bg_img_A,'B',bg_img_B);
    end
    bg_img_A = [];
    bg_img_B = [];
    stereo_src = struct('filepath',{filepath},'framenum',framenum,'framepart',framepart);
    if isempty(framepart)
        stereo_src.framepart = zeros(amount_input_imgs,0); % no rows given: whole image
    end
end
for ensemble_i1=1:2:amount_input_imgs
    if isempty(video_frame_selection) && read_via_read_frame
        image1 = import.read_frame(stereo_src, ensemble_i1, cam, stereo_bg);
        image2 = import.read_frame(stereo_src, ensemble_i1+1, cam, stereo_bg);
    elseif isempty(video_frame_selection) %list with image files was passed
        %detect if it is b16 or standard pixel image
        [~,~,ext] = fileparts(filepath{1});
        if strcmp(ext,'.b16')
            image1=import.f_readB16(filepath{ensemble_i1});
            image2=import.f_readB16(filepath{ensemble_i1+1});
            image1 = preproc.cam_undistort_with(image1, cam);
            image2 = preproc.cam_undistort_with(image2, cam);
        else
            if isempty(framepart); fp1=[]; fp2=[]; else; fp1=framepart(ensemble_i1,:); fp2=framepart(ensemble_i1+1,:); end
            image1=import.imread_wrapper(filepath{ensemble_i1},framenum(ensemble_i1),fp1);
            image2=import.imread_wrapper(filepath{ensemble_i1+1},framenum(ensemble_i1+1),fp2);
            image1 = preproc.cam_undistort_with(image1, cam);
            image2 = preproc.cam_undistort_with(image2, cam);
        end
    else % video file was passed
        image1 = read(filepath,video_frame_selection(ensemble_i1));
        image2 = read(filepath,video_frame_selection(ensemble_i1+1));
    end
    if size(image1,3)>1
        image1=uint8(mean(image1,3));
        image2=uint8(mean(image2,3));
        %disp('Warning: To optimize speed, your images should be grayscale, 8 bit!')
    end
    %Subtract background (if existent)
    if ~isempty(bg_img_A)
        image1=image1-bg_img_A;
    end
    if ~isempty(bg_img_B)
        image2=image2-bg_img_B;
    end
    [minintens1, maxintens1] = intensity_limits(image1, autolimit, minintens, maxintens);
    [minintens2, maxintens2] = intensity_limits(image2, autolimit, minintens, maxintens);
image1 = preproc.PIVlab_preproc( ...
    in=image1, roirect=roi_inpt, clahe=clahe, clahesize=clahesize, ...
    highp=highp, highpsize=highpsize, intenscap=intenscap, ...
    wienerwurst=wienerwurst, wienerwurstsize=wienerwurstsize, ...
    minintens=minintens1, maxintens=maxintens1);
image2 = preproc.PIVlab_preproc( ...
    in=image2, roirect=roi_inpt, clahe=clahe, clahesize=clahesize, ...
    highp=highp, highpsize=highpsize, intenscap=intenscap, ...
    wienerwurst=wienerwurst, wienerwurstsize=wienerwurstsize, ...
    minintens=minintens2, maxintens=maxintens2);

    %% calculate the average mask that will be applied in the very end. It will remove all vectors where 100% of the input images have been masked.
    %prepare a matrix for calculating the average mask of all images
    if ensemble_i1==1
        if isempty(converted_mask)
            average_mask = zeros(size(image1));
        else
            average_mask=zeros(size(converted_mask{1,1}));
            try
                for ii = 1: size(converted_mask,1)
                    average_mask= average_mask + converted_mask{ii,1};
                end
            catch
                cancel = 1;
                if isempty(use_gui) || use_gui
                    try
                        hgui=getappdata(0,'hgui');
                        setappdata(hgui, 'cancel', cancel);
                    catch
                    end
                end
                disp('')
                disp('Error: Image dimensions inconsistent!')
                if ~isdeployed && desktop('-inuse') %no Command Window in matlab -batch / -nodesktop (usejava('desktop') is 0 in the R2026b desktop)
                    %#exclude commandwindow
                    commandwindow
                end
                drawnow;
                break
            end
        end
    end
    if isempty(converted_mask) || numel(converted_mask) < floor((ensemble_i1+1)/2)
        mask_inpt = zeros(size(image1));
    else
        mask_inpt = converted_mask{floor((ensemble_i1+1)/2),1};
    end
    if numel(roi_inpt)>0
        xroi=roi_inpt(1);
        yroi=roi_inpt(2);
        widthroi=roi_inpt(3);
        heightroi=roi_inpt(4);
        image1_roi=double(image1(yroi:yroi+heightroi,xroi:xroi+widthroi));
        image2_roi=double(image2(yroi:yroi+heightroi,xroi:xroi+widthroi));
        mask_inpt_roi = mask_inpt(yroi:yroi+heightroi,xroi:xroi+widthroi);
        average_mask_roi = average_mask(yroi:yroi+heightroi,xroi:xroi+widthroi);
        % pixel 1 of the cut-out is image pixel xroi / yroi: image position = position in the cut-out + xroi-1
        xroi=xroi-1;
        yroi=yroi-1;
    else
        xroi=0;
        yroi=0;
        image1_roi=double(image1);
        image2_roi=double(image2);
        mask_inpt_roi = mask_inpt;
        average_mask_roi = average_mask;
    end
    % the image area must hold one interrogation area, with several passes two vectors in each
    % direction (interpolation between the passes); otherwise the analysis fails with an index error
    min_size = interrogationarea;
    if passes > 1
        min_size = interrogationarea + step;
    end
    if size(image1_roi,1) < min_size || size(image1_roi,2) < min_size
        error('PIVlab:areaTooSmall', ['The analysed image area (%d x %d px) is too small for an interrogation area of %d px ' ...
            '(at least %d x %d px are needed). Use a smaller interrogation area or a larger ROI.'], ...
            size(image1_roi,2), size(image1_roi,1), interrogationarea, min_size, min_size);
    end
    mask=mask_inpt_roi;
    gen_image1_roi = image1_roi;
    gen_image2_roi = image2_roi;


    miniy=1+(ceil(interrogationarea/2));
    minix=1+(ceil(interrogationarea/2));
    maxiy=step*(floor(size(image1_roi,1)/step))-(interrogationarea-1)+(ceil(interrogationarea/2)); %statt size deltax von ROI nehmen
    maxix=step*(floor(size(image1_roi,2)/step))-(interrogationarea-1)+(ceil(interrogationarea/2));

    numelementsy=floor((maxiy-miniy)/step+1);
    numelementsx=floor((maxix-minix)/step+1);

    LAy=miniy;
    LAx=minix;
    LUy=size(image1_roi,1)-maxiy;
    LUx=size(image1_roi,2)-maxix;
    shift4centery=round((LUy-LAy)/2);
    shift4centerx=round((LUx-LAx)/2);
    if shift4centery<0 %shift4center will be negative if in the unshifted case the left border is bigger than the right border. the vectormatrix is hence not centered on the image. the matrix cannot be shifted more towards the left border because then image2_crop would have a negative index. The only way to center the matrix would be to remove a column of vectors on the right side. but then we weould have less data....
        shift4centery=0;
    end
    if shift4centerx<0 %shift4center will be negative if in the unshifted case the left border is bigger than the right border. the vectormatrix is hence not centered on the image. the matrix cannot be shifted more towards the left border because then image2_crop would have a negative index. The only way to center the matrix would be to remove a column of vectors on the right side. but then we weould have less data....
        shift4centerx=0;
    end
    miniy=miniy+shift4centery;
    minix=minix+shift4centerx;
    maxix=maxix+shift4centerx;
    maxiy=maxiy+shift4centery;

    image1_roi=padarray(image1_roi,[ceil(interrogationarea/2) ceil(interrogationarea/2)], min(min(image1_roi)));
    image2_roi=padarray(image2_roi,[ceil(interrogationarea/2) ceil(interrogationarea/2)], min(min(image1_roi)));
    mask=padarray(mask,[ceil(interrogationarea/2) ceil(interrogationarea/2)],0);

    if (rem(interrogationarea,2) == 0) %for the subpixel displacement measurement
        SubPixOffset=1;
    else
        SubPixOffset=0.5;
    end
    xtable=zeros(numelementsy,numelementsx);
    ytable=xtable; %#ok<*NASGU>
    utable=xtable;
    vtable=xtable;
    typevector=ones(numelementsy,numelementsx);

    %% MAINLOOP
    if ~isempty(use_gui) && ~use_gui %called from the command-line API: never touch an open GUI
        GUI_avail=0;
    else
        try %check if used from GUI
            handles=guihandles(getappdata(0,'hgui'));
            GUI_avail=1;
            hgui=getappdata(0,'hgui');
            pivlab_axis=getappdata(hgui, 'pivlab_axis'); %display axis (may be on the second monitor)
            cancel=getappdata(hgui, 'cancel');
            if cancel == 1
                break
                %disp('user cancelled');
            end

        catch %#ok<CTCH>
            GUI_avail=0;
            disp('no GUI')
        end
    end
    % divide images by small pictures
    % new index for image1_roi and image2_roi
    s0 = (repmat((miniy:step:maxiy)'-1, 1,numelementsx) + repmat(((minix:step:maxix)-1)*size(image1_roi, 1), numelementsy,1))';
    s0 = permute(s0(:), [2 3 1]);
    s1 = repmat((1:interrogationarea)',1,interrogationarea) + repmat(((1:interrogationarea)-1)*size(image1_roi, 1),interrogationarea,1);
    ss1 = repmat(s1, [1, 1, size(s0,3)])+repmat(s0, [interrogationarea, interrogationarea, 1]);

    image1_cut = image1_roi(ss1);
    image2_cut = image2_roi(ss1);

    if do_pad==1 && passes == 1 %only on first pass
        %subtract mean to avoid high frequencies at border of correlation:
        image1_cut=image1_cut-mean(image1_cut,[1 2]);
        image2_cut=image2_cut-mean(image2_cut,[1 2]);
        % padding (faster than padarray) to get the linear correlation:
        image1_cut=[image1_cut zeros(interrogationarea,interrogationarea-1,size(image1_cut,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image1_cut,3))];
        image2_cut=[image2_cut zeros(interrogationarea,interrogationarea-1,size(image2_cut,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image2_cut,3))];
    end
    %do fft2:

    result_conv = fftshift(fftshift(real(ifft2(conj(fft2(image1_cut)).*fft2(image2_cut))), 1), 2);
    if do_pad==1 && passes == 1
        %cropping of correlation matrix:
        result_conv =result_conv((interrogationarea/2):(3*interrogationarea/2)-1,(interrogationarea/2):(3*interrogationarea/2)-1,:);
    end

    %% repeated  Correlation in the first pass (might make sense to repeat more often to make it even more robust...)
    if repeat == 1 && passes == 1
        ms=round(step/4); %multishift parameter so groß wie viertel int window
        %Shift left bot
        s0B = (repmat((miniy+ms:step:maxiy+ms)'-1, 1,numelementsx) + repmat(((minix-ms:step:maxix-ms)-1)*size(image1_roi, 1), numelementsy,1))';
        s0B = permute(s0B(:), [2 3 1]);
        s1B = repmat((1:interrogationarea)',1,interrogationarea) + repmat(((1:interrogationarea)-1)*size(image1_roi, 1),interrogationarea,1);
        ss1B = repmat(s1B, [1, 1, size(s0B,3)])+repmat(s0B, [interrogationarea, interrogationarea, 1]);
        image1_cutB = image1_roi(ss1B);
        image2_cutB = image2_roi(ss1B);
        if do_pad==1 && passes == 1
            %subtract mean to avoid high frequencies at border of correlation:
            image1_cutB=image1_cutB-mean(image1_cutB,[1 2]);
            image2_cutB=image2_cutB-mean(image2_cutB,[1 2]);
            % padding (faster than padarray) to get the linear correlation:
            image1_cutB=[image1_cutB zeros(interrogationarea,interrogationarea-1,size(image1_cutB,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image1_cutB,3))];
            image2_cutB=[image2_cutB zeros(interrogationarea,interrogationarea-1,size(image2_cutB,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image2_cutB,3))];
        end
        result_convB = fftshift(fftshift(real(ifft2(conj(fft2(image1_cutB)).*fft2(image2_cutB))), 1), 2);
        if do_pad==1 && passes == 1
            %cropping of correlation matrix:
            result_convB =result_convB((interrogationarea/2):(3*interrogationarea/2)-1,(interrogationarea/2):(3*interrogationarea/2)-1,:);
        end

        %Shift right bot
        s0C = (repmat((miniy+ms:step:maxiy+ms)'-1, 1,numelementsx) + repmat(((minix+ms:step:maxix+ms)-1)*size(image1_roi, 1), numelementsy,1))';
        s0C = permute(s0C(:), [2 3 1]);
        s1C = repmat((1:interrogationarea)',1,interrogationarea) + repmat(((1:interrogationarea)-1)*size(image1_roi, 1),interrogationarea,1);
        ss1C = repmat(s1C, [1, 1, size(s0C,3)])+repmat(s0C, [interrogationarea, interrogationarea, 1]);
        image1_cutC = image1_roi(ss1C);
        image2_cutC = image2_roi(ss1C);
        if do_pad==1 && passes == 1
            %subtract mean to avoid high frequencies at border of correlation:
            image1_cutC=image1_cutC-mean(image1_cutC,[1 2]);
            image2_cutC=image2_cutC-mean(image2_cutC,[1 2]);
            % padding (faster than padarray) to get the linear correlation:
            image1_cutC=[image1_cutC zeros(interrogationarea,interrogationarea-1,size(image1_cutC,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image1_cutC,3))];
            image2_cutC=[image2_cutC zeros(interrogationarea,interrogationarea-1,size(image2_cutC,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image2_cutC,3))];
        end
        result_convC = fftshift(fftshift(real(ifft2(conj(fft2(image1_cutC)).*fft2(image2_cutC))), 1), 2);
        if do_pad==1 && passes == 1
            %cropping of correlation matrix:
            result_convC =result_convC((interrogationarea/2):(3*interrogationarea/2)-1,(interrogationarea/2):(3*interrogationarea/2)-1,:);
        end

        %Shift left top
        s0D = (repmat((miniy-ms:step:maxiy-ms)'-1, 1,numelementsx) + repmat(((minix-ms:step:maxix-ms)-1)*size(image1_roi, 1), numelementsy,1))';
        s0D = permute(s0D(:), [2 3 1]);
        s1D = repmat((1:interrogationarea)',1,interrogationarea) + repmat(((1:interrogationarea)-1)*size(image1_roi, 1),interrogationarea,1);
        ss1D = repmat(s1D, [1, 1, size(s0D,3)])+repmat(s0D, [interrogationarea, interrogationarea, 1]);
        image1_cutD = image1_roi(ss1D);
        image2_cutD = image2_roi(ss1D);

        if do_pad==1 && passes == 1
            %subtract mean to avoid high frequencies at border of correlation:
            image1_cutD=image1_cutD-mean(image1_cutD,[1 2]);
            image2_cutD=image2_cutD-mean(image2_cutD,[1 2]);
            % padding (faster than padarray) to get the linear correlation:
            image1_cutD=[image1_cutD zeros(interrogationarea,interrogationarea-1,size(image1_cutD,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image1_cutD,3))];
            image2_cutD=[image2_cutD zeros(interrogationarea,interrogationarea-1,size(image2_cutD,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image2_cutD,3))];
        end
        result_convD = fftshift(fftshift(real(ifft2(conj(fft2(image1_cutD)).*fft2(image2_cutD))), 1), 2);
        if do_pad==1 && passes == 1
            %cropping of correlation matrix:
            result_convD =result_convD((interrogationarea/2):(3*interrogationarea/2)-1,(interrogationarea/2):(3*interrogationarea/2)-1,:);
        end

        %Shift right top
        s0E = (repmat((miniy-ms:step:maxiy-ms)'-1, 1,numelementsx) + repmat(((minix+ms:step:maxix+ms)-1)*size(image1_roi, 1), numelementsy,1))';
        s0E = permute(s0E(:), [2 3 1]);
        s1E = repmat((1:interrogationarea)',1,interrogationarea) + repmat(((1:interrogationarea)-1)*size(image1_roi, 1),interrogationarea,1);
        ss1E = repmat(s1E, [1, 1, size(s0E,3)])+repmat(s0E, [interrogationarea, interrogationarea, 1]);
        image1_cutE = image1_roi(ss1E);
        image2_cutE = image2_roi(ss1E);
        if do_pad==1 && passes == 1
            %subtract mean to avoid high frequencies at border of correlation:
            image1_cutE=image1_cutE-mean(image1_cutE,[1 2]);
            image2_cutE=image2_cutE-mean(image2_cutE,[1 2]);
            % padding (faster than padarray) to get the linear correlation:
            image1_cutE=[image1_cutE zeros(interrogationarea,interrogationarea-1,size(image1_cutE,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image1_cutE,3))];
            image2_cutE=[image2_cutE zeros(interrogationarea,interrogationarea-1,size(image2_cutE,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image2_cutE,3))];
        end
        result_convE = fftshift(fftshift(real(ifft2(conj(fft2(image1_cutE)).*fft2(image2_cutE))), 1), 2);
        if do_pad==1 && passes == 1
            %cropping of correlation matrix:
            result_convE =result_convE((interrogationarea/2):(3*interrogationarea/2)-1,(interrogationarea/2):(3*interrogationarea/2)-1,:);
        end
        result_conv=result_conv.*result_convB.*result_convC.*result_convD.*result_convE;
    end

    if mask_auto == 1
        %das zentrum der Matrize (3x3) mit dem mittelwert ersetzen = Keine Autokorrelation
        %MARKER
        h = fspecial('gaussian', 3, 1.5);
        h=h/h(2,2);
        h=1-h;
        %h=repmat(h,1,1,size(result_conv,3));
        h=repmat(h,[1,1,size(result_conv,3)]);
        h=h.*result_conv((interrogationarea/2)+SubPixOffset-1:(interrogationarea/2)+SubPixOffset+1,(interrogationarea/2)+SubPixOffset-1:(interrogationarea/2)+SubPixOffset+1,:);
        result_conv((interrogationarea/2)+SubPixOffset-1:(interrogationarea/2)+SubPixOffset+1,(interrogationarea/2)+SubPixOffset-1:(interrogationarea/2)+SubPixOffset+1,:)=h;
    end
    %apply mask
    ii = find(mask(ss1(round(interrogationarea/2+1), round(interrogationarea/2+1), :)));
    result_conv(:,:, ii) = 0;
    %average the correlation matrices
    try
        result_conv_ensemble=result_conv_ensemble+result_conv;
    catch % older matlab releases
        result_conv_ensemble = zeros(size(result_conv));
        result_conv_ensemble=result_conv_ensemble+result_conv;
    end

    if GUI_avail==1
        progri=ensemble_i1/(amount_input_imgs)*100;
        from_total=from_total+1;
        set(handles.progress, 'string' , ['Pass ' int2str(1) ' progress: ' int2str(progri) '%' ])
        set(handles.overall, 'string' , ['Total progress: ' int2str(from_total / total_analyses_amount * 100) '%'])
        gui.update_progress(from_total / total_analyses_amount * 100)
        zeit=toc;
        done=from_total;
        tocome=total_analyses_amount-done;
        zeit=zeit/done*tocome;
        hrs=zeit/60^2;
        mins=(hrs-floor(hrs))*60;
        secs=(mins-floor(mins))*60;
        hrs=floor(hrs);
        mins=floor(mins);
        secs=floor(secs);
        set(handles.totaltime,'string', ['Time left: ' sprintf('%2.2d', hrs) 'h ' sprintf('%2.2d', mins) 'm ' sprintf('%2.2d', secs) 's']);

        %xxx update display every 10 frames...?
        %aber wie, dann müsste man peakfinder machen
        if skippy ==0
            [xtable,ytable,utable, vtable] = peakfinding (result_conv_ensemble, mask, interrogationarea,minix,step,maxix,miniy,maxiy,SubPixOffset,ss1,subpixfinder);
            if verLessThan('matlab','8.4')
                delete (findobj(pivlab_axis,'type', 'hggroup'))
            else
                delete (findobj(pivlab_axis,'type', 'quiver'))
            end
            %magnitude-colored vectors are line objects, not quivers
            delete (findobj(pivlab_axis,'Tag', 'pivlab_vector'))
            hold(pivlab_axis,'on');
            vecscale=str2double(get(handles.vectorscale,'string'));
            colorbar(pivlab_axis,'off')

            %u_table original gibts nicjt, braichts auch nicht...
            quiver (pivlab_axis,xtable(isnan(utable)==0)+xroi-interrogationarea/2,ytable(isnan(utable)==0)+yroi-interrogationarea/2,utable(isnan(utable)==0)*vecscale,vtable(isnan(utable)==0)*vecscale,'Color', [1-(from_total / total_analyses_amount) (from_total / total_analyses_amount) 0.15],'autoscale','off')
            %quiver ((findobj(getappdata(0,'hgui'),'type', 'axes')),xtable(isnan(utable)==1)+xroi-interrogationarea/2,ytable(isnan(utable)==1)+yroi-interrogationarea/2,utable(isnan(utable)==1)*vecscale,vtable(isnan(utable)==1)*vecscale,'Color',[0.7 0.15 0.15], 'autoscale','off')
            hold(pivlab_axis,'off')
            drawnow;
        end
        if skippy <10
            skippy=skippy+1;
        else
            skippy=0;
        end
        try
            drawnow limitrate
        catch
            drawnow
        end
    else
        if verbose, fprintf('.'); end
    end
    if passes==1 % only 1 pass selected, so correlation coefficient will be calculated in this (first & final) pass.
        if ensemble_i1==1 %first image pair
            correlation_map=zeros(size(typevector));
            corr_map_cnt=0;
        end
        for cor_i=1:size(image1_cut,3)
            correlation_map(cor_i)=correlation_map(cor_i) + corr2(image1_cut(:,:,cor_i),image2_cut(:,:,cor_i));
        end
        corr_map_cnt=corr_map_cnt+1;
    end
end
%correlation_map=[];
if cancel == 0
    %% Correlation matrix of pass 1 is done.
    [xtable,ytable,utable, vtable] = peakfinding (result_conv_ensemble, mask, interrogationarea,minix,step,maxix,miniy,maxiy,SubPixOffset,ss1,subpixfinder);
    for multipass=1:passes-1
        if multipass==passes-1
            imdeform = opts.imdeform_last_pass;
        end
        % unfortunately, preprocessing has to be done again for every pass, otherwise i would have to save the modified data somehow.
        % the positions in xtable / ytable are counted in the image padded by half the window of the previous pass:
        pad_old=ceil(interrogationarea/2);
        if multipass==1
            interrogationarea=round(int2/2)*2;
        end
        if multipass==2
            interrogationarea=round(int3/2)*2;
        end
        if multipass==3
            interrogationarea=round(int4/2)*2;
        end
        result_conv_ensemble = zeros(interrogationarea,interrogationarea); % prepare empty result_conv
        step=interrogationarea/2;

        %% predictor for the window deformation: prepared once per pass, the same for all image pairs
        %multipass validation, smoothing
        [utable,vtable] = postproc.PIVlab_postproc( ...
            u=utable, v=vtable, valid_vel=[], do_stdev_check=1, stdthresh=8, ...
            do_local_median=1, neigh_thresh=5); % same thresholds as piv_FFTmulti
        %replace nans
        utable=misc.inpaint_nans(utable,4);
        vtable=misc.inpaint_nans(vtable,4);
        %smooth predictor
        try
            if multipass<passes-1
                utable = misc.smoothn(utable,0.6); %stronger smoothing for first passes
                vtable = misc.smoothn(vtable,0.6);
            else
                utable = misc.smoothn(utable); %weaker smoothing for last pass
                vtable = misc.smoothn(vtable);
            end
        catch
            %old matlab versions: gaussian kernel
            h=fspecial('gaussian',5,1);
            utable=imfilter(utable,h,'replicate');
            vtable=imfilter(vtable,h,'replicate');
        end

        %bildkoordinaten neu errechnen (size of the cut-out without padding, the same in all image pairs):
        miniy=1+(ceil(interrogationarea/2));
        minix=1+(ceil(interrogationarea/2));
        maxiy=step*(floor(size(gen_image1_roi,1)/step))-(interrogationarea-1)+(ceil(interrogationarea/2)); %statt size deltax von ROI nehmen
        maxix=step*(floor(size(gen_image1_roi,2)/step))-(interrogationarea-1)+(ceil(interrogationarea/2));

        numelementsy=floor((maxiy-miniy)/step+1);
        numelementsx=floor((maxix-minix)/step+1);

        LAy=miniy;
        LAx=minix;
        LUy=size(gen_image1_roi,1)-maxiy;
        LUx=size(gen_image1_roi,2)-maxix;
        shift4centery=round((LUy-LAy)/2);
        shift4centerx=round((LUx-LAx)/2);
        if shift4centery<0 %shift4center will be negative if in the unshifted case the left border is bigger than the right border. the vectormatrix is hence not centered on the image. the matrix cannot be shifted more towards the left border because then image2_crop would have a negative index. The only way to center the matrix would be to remove a column of vectors on the right side. but then we weould have less data....
            shift4centery=0;
        end
        if shift4centerx<0 %shift4center will be negative if in the unshifted case the left border is bigger than the right border. the vectormatrix is hence not centered on the image. the matrix cannot be shifted more towards the left border because then image2_crop would have a negative index. The only way to center the matrix would be to remove a column of vectors on the right side. but then we weould have less data....
            shift4centerx=0;
        end
        miniy=miniy+shift4centery;
        minix=minix+shift4centerx;
        maxix=maxix+shift4centerx;
        maxiy=maxiy+shift4centery;

        if (rem(interrogationarea,2) == 0) %for the subpixel displacement measurement
            SubPixOffset=1;
        else
            SubPixOffset=0.5;
        end

        % positions of the previous pass, converted from the padding of the previous pass to the padding of this pass
        xtable_old=xtable-pad_old+ceil(interrogationarea/2);
        ytable_old=ytable-pad_old+ceil(interrogationarea/2);
        typevector=ones(numelementsy,numelementsx);
        xtable = repmat((minix:step:maxix), numelementsy, 1) + interrogationarea/2;
        ytable = repmat((miniy:step:maxiy)', 1, numelementsx) + interrogationarea/2;

        %xtable alt und neu geben koordinaten wo die vektoren herkommen.
        %d.h. u und v auf die gewuenschte groesse bringen+interpolieren
        utable=interp2(xtable_old,ytable_old,utable,xtable,ytable,'*spline');
        vtable=interp2(xtable_old,ytable_old,vtable,xtable,ytable,'*spline');

        utable_1= padarray(utable, [1,1], 'replicate');
        vtable_1= padarray(vtable, [1,1], 'replicate');

        %add 1 line around image for border regions... linear extrap

        firstlinex=xtable(1,:);
        firstlinex_intp=interp1(1:1:size(firstlinex,2),firstlinex,0:1:size(firstlinex,2)+1,'linear','extrap');
        xtable_1=repmat(firstlinex_intp,size(xtable,1)+2,1);

        firstliney=ytable(:,1);
        firstliney_intp=interp1(1:1:size(firstliney,1),firstliney,0:1:size(firstliney,1)+1,'linear','extrap')';
        ytable_1=repmat(firstliney_intp,1,size(ytable,2)+2);

        X=xtable_1; %original locations of vectors in whole image
        Y=ytable_1;
        U=utable_1; %interesting portion of u
        V=vtable_1; % "" of v

        X1=X(1,1):1:X(1,end)-1;
        Y1=(Y(1,1):1:Y(end,1)-1)';
        X1=repmat(X1,size(Y1, 1),1);
        Y1=repmat(Y1,1,size(X1, 2));

        U1 = interp2(X,Y,U,X1,Y1,'*linear');
        V1 = interp2(X,Y,V,X1,Y1,'*linear');

        xb = find(X1(1,:) == xtable_1(1,1));
        yb = find(Y1(:,1) == ytable_1(1,1));

        if GUI_avail==1 % show the predictor of this pass
            if verLessThan('matlab','8.4')
                delete (findobj(pivlab_axis,'type', 'hggroup'))
            else
                delete (findobj(pivlab_axis,'type', 'quiver'))
            end
            %magnitude-colored vectors are line objects, not quivers
            delete (findobj(pivlab_axis,'Tag', 'pivlab_vector'))
            hold(pivlab_axis,'on');
            vecscale=str2double(get(handles.vectorscale,'string'));
            colorbar(pivlab_axis,'off')
            quiver (pivlab_axis,xtable+xroi-ceil(interrogationarea/2),ytable+yroi-ceil(interrogationarea/2),utable*vecscale,vtable*vecscale,'Color', [1-(from_total / total_analyses_amount) (from_total / total_analyses_amount) 0.15],'autoscale','off')
            drawnow
            hold(pivlab_axis,'off')
        end

        for ensemble_i1=1:2:amount_input_imgs
            if isempty(video_frame_selection) && read_via_read_frame
                image1 = import.read_frame(stereo_src, ensemble_i1, cam, stereo_bg);
                image2 = import.read_frame(stereo_src, ensemble_i1+1, cam, stereo_bg);
            elseif isempty(video_frame_selection) %list with image files was passed
                if strcmp(ext,'.b16')
                    image1=import.f_readB16(filepath{ensemble_i1});
                    image2=import.f_readB16(filepath{ensemble_i1+1});
                    image1 = preproc.cam_undistort_with(image1, cam);
                    image2 = preproc.cam_undistort_with(image2, cam);
                else
                    if isempty(framepart); fp1=[]; fp2=[]; else; fp1=framepart(ensemble_i1,:); fp2=framepart(ensemble_i1+1,:); end
                    image1=import.imread_wrapper(filepath{ensemble_i1},framenum(ensemble_i1),fp1);
                    image2=import.imread_wrapper(filepath{ensemble_i1+1},framenum(ensemble_i1+1),fp2);
                    image1 = preproc.cam_undistort_with(image1, cam);
                    image2 = preproc.cam_undistort_with(image2, cam);
                end
            else % video file was passed
                image1 = read(filepath,video_frame_selection(ensemble_i1));
                image2 = read(filepath,video_frame_selection(ensemble_i1+1));
            end
            if size(image1,3)>1
                image1=uint8(mean(image1,3));
                image2=uint8(mean(image2,3));
            end
            %subtract bg if present
            if ~isempty(bg_img_A)
                image1=image1-bg_img_A;
            end
            if ~isempty(bg_img_B)
                image2=image2-bg_img_B;
            end
            [minintens1, maxintens1] = intensity_limits(image1, autolimit, minintens, maxintens);
            [minintens2, maxintens2] = intensity_limits(image2, autolimit, minintens, maxintens);
image1 = preproc.PIVlab_preproc( ...
    in=image1, roirect=roi_inpt, clahe=clahe, clahesize=clahesize, ...
    highp=highp, highpsize=highpsize, intenscap=intenscap, ...
    wienerwurst=wienerwurst, wienerwurstsize=wienerwurstsize, ...
    minintens=minintens1, maxintens=maxintens1);
image2 = preproc.PIVlab_preproc( ...
    in=image2, roirect=roi_inpt, clahe=clahe, clahesize=clahesize, ...
    highp=highp, highpsize=highpsize, intenscap=intenscap, ...
    wienerwurst=wienerwurst, wienerwurstsize=wienerwurstsize, ...
    minintens=minintens2, maxintens=maxintens2);
            if isempty(converted_mask) || numel(converted_mask) < floor((ensemble_i1+1)/2)
                mask_inpt = zeros(size(image1));
            else
                mask_inpt = converted_mask{floor((ensemble_i1+1)/2),1};
            end
            if numel(roi_inpt)>0
                xroi=roi_inpt(1);
                yroi=roi_inpt(2);
                widthroi=roi_inpt(3);
                heightroi=roi_inpt(4);
                image1_roi=double(image1(yroi:yroi+heightroi,xroi:xroi+widthroi));
                image2_roi=double(image2(yroi:yroi+heightroi,xroi:xroi+widthroi));
                mask_inpt_roi = mask_inpt(yroi:yroi+heightroi,xroi:xroi+widthroi);
                % pixel 1 of the cut-out is image pixel xroi / yroi: image position = position in the cut-out + xroi-1
                xroi=xroi-1;
                yroi=yroi-1;
            else
                xroi=0;
                yroi=0;
                image1_roi=double(image1);
                image2_roi=double(image2);
                mask_inpt_roi = mask_inpt;
            end
            mask=mask_inpt_roi;
            gen_image1_roi = image1_roi;
            gen_image2_roi = image2_roi;
            if GUI_avail==1
                progri=ensemble_i1/(amount_input_imgs)*100;
                from_total=from_total+1;
                set(handles.progress, 'string' , ['Pass ' int2str(multipass+1) ' progress: ' int2str(progri) '%' ])
                set(handles.overall, 'string' , ['Total progress: ' int2str(from_total / total_analyses_amount * 100) '%'])
                gui.update_progress(from_total / total_analyses_amount * 100)
                zeit=toc;
                done=from_total;
                tocome=total_analyses_amount-done;
                zeit=zeit/done*tocome;
                hrs=zeit/60^2;
                mins=(hrs-floor(hrs))*60;
                secs=(mins-floor(mins))*60;
                hrs=floor(hrs);
                mins=floor(mins);
                secs=floor(secs);
                set(handles.totaltime,'string', ['Time left: ' sprintf('%2.2d', hrs) 'h ' sprintf('%2.2d', mins) 'm ' sprintf('%2.2d', secs) 's']);
                try
                    drawnow limitrate
                catch
                    drawnow
                end
            else
                if verbose, fprintf('.'); end
            end
            if GUI_avail==1
                cancel=getappdata(hgui, 'cancel');
                if cancel == 1
                    break
                    %disp('user cancelled');
                end
            end
            % padding with half the window of this pass (as the grid and the predictor prepared above)
            image1_roi=padarray(image1_roi,[ceil(interrogationarea/2) ceil(interrogationarea/2)], min(min(image1_roi)));
            image2_roi=padarray(image2_roi,[ceil(interrogationarea/2) ceil(interrogationarea/2)], min(min(image1_roi)));
            mask=padarray(mask,[ceil(interrogationarea/2) ceil(interrogationarea/2)],0);

            image2_crop_i1 = interp2(1:size(image2_roi,2),(1:size(image2_roi,1))',double(image2_roi),X1+U1,Y1+V1,imdeform); %linear is 3x faster and looks ok...

            % divide images by small pictures
            % new index for image1_roi
            s0 = (repmat((miniy:step:maxiy)'-1, 1,numelementsx) + repmat(((minix:step:maxix)-1)*size(image1_roi, 1), numelementsy,1))';
            s0 = permute(s0(:), [2 3 1]);
            s1 = repmat((1:interrogationarea)',1,interrogationarea) + repmat(((1:interrogationarea)-1)*size(image1_roi, 1),interrogationarea,1);
            ss1 = repmat(s1, [1, 1, size(s0,3)]) + repmat(s0, [interrogationarea, interrogationarea, 1]);
            % new index for image2_crop_i1
            s0 = (repmat(yb-step+step*(1:numelementsy)'-1, 1,numelementsx) + repmat((xb-step+step*(1:numelementsx)-1)*size(image2_crop_i1, 1), numelementsy,1))';
            s0 = permute(s0(:), [2 3 1]) - s0(1);
            s2 = repmat((1:2*step)',1,2*step) + repmat(((1:2*step)-1)*size(image2_crop_i1, 1),2*step,1);
            ss2 = repmat(s2, [1, 1, size(s0,3)]) + repmat(s0, [interrogationarea, interrogationarea, 1]);
            image1_cut = image1_roi(ss1);
            image2_cut = image2_crop_i1(ss2);
            if do_pad==1 && multipass==passes-1
                %subtract mean to avoid high frequencies at border of correlation:
                image1_cut=image1_cut-mean(image1_cut,[1 2]);
                image2_cut=image2_cut-mean(image2_cut,[1 2]);

                % padding (faster than padarray) to get the linear correlation:
                image1_cut=[image1_cut zeros(interrogationarea,interrogationarea-1,size(image1_cut,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image1_cut,3))];
                image2_cut=[image2_cut zeros(interrogationarea,interrogationarea-1,size(image2_cut,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image2_cut,3))];
            end
            %do fft2:
            result_conv = fftshift(fftshift(real(ifft2(conj(fft2(image1_cut)).*fft2(image2_cut))), 1), 2);
            if do_pad==1 && multipass==passes-1
                %cropping of correlation matrix:
                result_conv =result_conv((interrogationarea/2):(3*interrogationarea/2)-1,(interrogationarea/2):(3*interrogationarea/2)-1,:);
            end

            %% repeated correlation
            if repeat == 1 && multipass==passes-1
                ms=round(step/4); %multishift parameter so groß wie viertel int window

                %Shift left bot
                image2_crop_i1 = interp2(1:size(image2_roi,2),(1:size(image2_roi,1))',double(image2_roi),X1+U1-ms,Y1+V1+ms,imdeform); %linear is 3x faster and looks ok...
                xb = find(X1(1,:) == xtable_1(1,1));
                yb = find(Y1(:,1) == ytable_1(1,1));
                s0 = (repmat((miniy+ms:step:maxiy+ms)'-1, 1,numelementsx) + repmat(((minix-ms:step:maxix-ms)-1)*size(image1_roi, 1), numelementsy,1))';
                s0 = permute(s0(:), [2 3 1]);
                s1 = repmat((1:interrogationarea)',1,interrogationarea) + repmat(((1:interrogationarea)-1)*size(image1_roi, 1),interrogationarea,1);
                ss1 = repmat(s1, [1, 1, size(s0,3)]) + repmat(s0, [interrogationarea, interrogationarea, 1]);
                s0 = (repmat(yb-step+step*(1:numelementsy)'-1, 1,numelementsx) + repmat((xb-step+step*(1:numelementsx)-1)*size(image2_crop_i1, 1), numelementsy,1))';
                s0 = permute(s0(:), [2 3 1]) - s0(1);
                s2 = repmat((1:2*step)',1,2*step) + repmat(((1:2*step)-1)*size(image2_crop_i1, 1),2*step,1);
                ss2 = repmat(s2, [1, 1, size(s0,3)]) + repmat(s0, [interrogationarea, interrogationarea, 1]);
                image1_cut = image1_roi(ss1);
                image2_cut = image2_crop_i1(ss2);
                if do_pad==1 && multipass==passes-1
                    %subtract mean to avoid high frequencies at border of correlation:

                    image1_cut=image1_cut-mean(image1_cut,[1 2]);
                    image2_cut=image2_cut-mean(image2_cut,[1 2]);

                    % padding (faster than padarray) to get the linear correlation:
                    image1_cut=[image1_cut zeros(interrogationarea,interrogationarea-1,size(image1_cut,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image1_cut,3))];
                    image2_cut=[image2_cut zeros(interrogationarea,interrogationarea-1,size(image2_cut,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image2_cut,3))];
                end
                result_convB = fftshift(fftshift(real(ifft2(conj(fft2(image1_cut)).*fft2(image2_cut))), 1), 2);
                if do_pad==1 && multipass==passes-1
                    %cropping of correlation matrix:
                    result_convB =result_convB((interrogationarea/2):(3*interrogationarea/2)-1,(interrogationarea/2):(3*interrogationarea/2)-1,:);
                end
                %Shift right bot
                image2_crop_i1 = interp2(1:size(image2_roi,2),(1:size(image2_roi,1))',double(image2_roi),X1+U1+ms,Y1+V1+ms,imdeform); %linear is 3x faster and looks ok...
                xb = find(X1(1,:) == xtable_1(1,1));
                yb = find(Y1(:,1) == ytable_1(1,1));
                s0 = (repmat((miniy+ms:step:maxiy+ms)'-1, 1,numelementsx) + repmat(((minix+ms:step:maxix+ms)-1)*size(image1_roi, 1), numelementsy,1))';
                s0 = permute(s0(:), [2 3 1]);
                s1 = repmat((1:interrogationarea)',1,interrogationarea) + repmat(((1:interrogationarea)-1)*size(image1_roi, 1),interrogationarea,1);
                ss1 = repmat(s1, [1, 1, size(s0,3)]) + repmat(s0, [interrogationarea, interrogationarea, 1]);
                s0 = (repmat(yb-step+step*(1:numelementsy)'-1, 1,numelementsx) + repmat((xb-step+step*(1:numelementsx)-1)*size(image2_crop_i1, 1), numelementsy,1))';
                s0 = permute(s0(:), [2 3 1]) - s0(1);
                s2 = repmat((1:2*step)',1,2*step) + repmat(((1:2*step)-1)*size(image2_crop_i1, 1),2*step,1);
                ss2 = repmat(s2, [1, 1, size(s0,3)]) + repmat(s0, [interrogationarea, interrogationarea, 1]);
                image1_cut = image1_roi(ss1);
                image2_cut = image2_crop_i1(ss2);
                if do_pad==1 && multipass==passes-1
                    %subtract mean to avoid high frequencies at border of correlation:

                    image1_cut=image1_cut-mean(image1_cut,[1 2]);
                    image2_cut=image2_cut-mean(image2_cut,[1 2]);

                    % padding (faster than padarray) to get the linear correlation:
                    image1_cut=[image1_cut zeros(interrogationarea,interrogationarea-1,size(image1_cut,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image1_cut,3))];
                    image2_cut=[image2_cut zeros(interrogationarea,interrogationarea-1,size(image2_cut,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image2_cut,3))];
                end
                result_convC = fftshift(fftshift(real(ifft2(conj(fft2(image1_cut)).*fft2(image2_cut))), 1), 2);
                if do_pad==1 && multipass==passes-1
                    %cropping of correlation matrix:
                    result_convC =result_convC((interrogationarea/2):(3*interrogationarea/2)-1,(interrogationarea/2):(3*interrogationarea/2)-1,:);
                end
                %Shift left top
                image2_crop_i1 = interp2(1:size(image2_roi,2),(1:size(image2_roi,1))',double(image2_roi),X1+U1-ms,Y1+V1-ms,imdeform); %linear is 3x faster and looks ok...
                xb = find(X1(1,:) == xtable_1(1,1));
                yb = find(Y1(:,1) == ytable_1(1,1));
                s0 = (repmat((miniy-ms:step:maxiy-ms)'-1, 1,numelementsx) + repmat(((minix-ms:step:maxix-ms)-1)*size(image1_roi, 1), numelementsy,1))';
                s0 = permute(s0(:), [2 3 1]);
                s1 = repmat((1:interrogationarea)',1,interrogationarea) + repmat(((1:interrogationarea)-1)*size(image1_roi, 1),interrogationarea,1);
                ss1 = repmat(s1, [1, 1, size(s0,3)]) + repmat(s0, [interrogationarea, interrogationarea, 1]);
                s0 = (repmat(yb-step+step*(1:numelementsy)'-1, 1,numelementsx) + repmat((xb-step+step*(1:numelementsx)-1)*size(image2_crop_i1, 1), numelementsy,1))';
                s0 = permute(s0(:), [2 3 1]) - s0(1);
                s2 = repmat((1:2*step)',1,2*step) + repmat(((1:2*step)-1)*size(image2_crop_i1, 1),2*step,1);
                ss2 = repmat(s2, [1, 1, size(s0,3)]) + repmat(s0, [interrogationarea, interrogationarea, 1]);
                image1_cut = image1_roi(ss1);
                image2_cut = image2_crop_i1(ss2);
                if do_pad==1 && multipass==passes-1
                    %subtract mean to avoid high frequencies at border of correlation:

                    image1_cut=image1_cut-mean(image1_cut,[1 2]);
                    image2_cut=image2_cut-mean(image2_cut,[1 2]);

                    % padding (faster than padarray) to get the linear correlation:
                    image1_cut=[image1_cut zeros(interrogationarea,interrogationarea-1,size(image1_cut,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image1_cut,3))];
                    image2_cut=[image2_cut zeros(interrogationarea,interrogationarea-1,size(image2_cut,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image2_cut,3))];
                end
                result_convD = fftshift(fftshift(real(ifft2(conj(fft2(image1_cut)).*fft2(image2_cut))), 1), 2);
                if do_pad==1 && multipass==passes-1
                    %cropping of correlation matrix:
                    result_convD =result_convD((interrogationarea/2):(3*interrogationarea/2)-1,(interrogationarea/2):(3*interrogationarea/2)-1,:);
                end
                %Shift right top
                image2_crop_i1 = interp2(1:size(image2_roi,2),(1:size(image2_roi,1))',double(image2_roi),X1+U1+ms,Y1+V1-ms,imdeform); %linear is 3x faster and looks ok...
                xb = find(X1(1,:) == xtable_1(1,1));
                yb = find(Y1(:,1) == ytable_1(1,1));
                s0 = (repmat((miniy-ms:step:maxiy-ms)'-1, 1,numelementsx) + repmat(((minix+ms:step:maxix+ms)-1)*size(image1_roi, 1), numelementsy,1))';
                s0 = permute(s0(:), [2 3 1]);
                s1 = repmat((1:interrogationarea)',1,interrogationarea) + repmat(((1:interrogationarea)-1)*size(image1_roi, 1),interrogationarea,1);
                ss1 = repmat(s1, [1, 1, size(s0,3)]) + repmat(s0, [interrogationarea, interrogationarea, 1]);
                s0 = (repmat(yb-step+step*(1:numelementsy)'-1, 1,numelementsx) + repmat((xb-step+step*(1:numelementsx)-1)*size(image2_crop_i1, 1), numelementsy,1))';
                s0 = permute(s0(:), [2 3 1]) - s0(1);
                s2 = repmat((1:2*step)',1,2*step) + repmat(((1:2*step)-1)*size(image2_crop_i1, 1),2*step,1);
                ss2 = repmat(s2, [1, 1, size(s0,3)]) + repmat(s0, [interrogationarea, interrogationarea, 1]);
                image1_cut = image1_roi(ss1);
                image2_cut = image2_crop_i1(ss2);
                if do_pad==1 && multipass==passes-1
                    %subtract mean to avoid high frequencies at border of correlation:

                    image1_cut=image1_cut-mean(image1_cut,[1 2]);
                    image2_cut=image2_cut-mean(image2_cut,[1 2]);

                    % padding (faster than padarray) to get the linear correlation:
                    image1_cut=[image1_cut zeros(interrogationarea,interrogationarea-1,size(image1_cut,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image1_cut,3))];
                    image2_cut=[image2_cut zeros(interrogationarea,interrogationarea-1,size(image2_cut,3)); zeros(interrogationarea-1,2*interrogationarea-1,size(image2_cut,3))];
                end
                result_convE = fftshift(fftshift(real(ifft2(conj(fft2(image1_cut)).*fft2(image2_cut))), 1), 2);
                if do_pad==1 && multipass==passes-1
                    %cropping of correlation matrix:
                    result_convE =result_convE((interrogationarea/2):(3*interrogationarea/2)-1,(interrogationarea/2):(3*interrogationarea/2)-1,:);
                end
                result_conv=result_conv.*result_convB.*result_convC.*result_convD.*result_convE;
            end


            if mask_auto == 1
                %limit peak search arena....
                emptymatrix=zeros(size(result_conv,1),size(result_conv,2),size(result_conv,3));
                %emptymatrix=emptymatrix+0.1;
                if interrogationarea > 8 % masking central peak will not work for extrmely small interrogation areas. And it also doesn't make sense.
                    sizeones=4;
                    %h = fspecial('gaussian', sizeones*2+1,1);
                    h=fspecial('disk',4);
                    h=h/max(max(h));
                    %h=repmat(h,1,1,size(result_conv,3));
                    h=repmat(h,[1,1,size(result_conv,3)]);
                    emptymatrix((interrogationarea/2)+SubPixOffset-sizeones:(interrogationarea/2)+SubPixOffset+sizeones,(interrogationarea/2)+SubPixOffset-sizeones:(interrogationarea/2)+SubPixOffset+sizeones,:)=h;
                    result_conv = result_conv .* emptymatrix;
                else
                    disp('All interrogation areas must be larger than 8 pixels for disabling auto correlation successfully.')
                end
            end

            %apply mask ---
            ii = find(mask(ss1(round(interrogationarea/2+1), round(interrogationarea/2+1), :)));
            result_conv(:,:, ii) = 0;
            %add alle result_conv
            try
                result_conv_ensemble=result_conv_ensemble+result_conv;
            catch % older matlab releases
                result_conv_ensemble = zeros(size(result_conv));
                result_conv_ensemble=result_conv_ensemble+result_conv;
            end

            if multipass==passes-1 %correlation strength only in last pass

                if ensemble_i1==1 %first image pair
                    correlation_map=zeros(size(typevector));
                    corr_map_cnt=0;
                end
                %Correlation strength
                for cor_i=1:size(image1_cut,3)
                    correlation_map(cor_i)=correlation_map(cor_i)+corr2(image1_cut(:,:,cor_i),image2_cut(:,:,cor_i));
                end
                corr_map_cnt=corr_map_cnt+1;
            end
        end
        [xtable,ytable,utable2, vtable2] = peakfinding (result_conv_ensemble, [], interrogationarea,minix,step,maxix,miniy,maxiy,SubPixOffset,ss1,subpixfinder);
        utable = utable+utable2;
        vtable = vtable+vtable2;
    end
    if cancel == 0
        %mask only if all frames are masked
        %apply mask
        nrx=0;
        nrxreal=0;
        nry=0;
        average_mask_roi=padarray(average_mask_roi,[ceil(interrogationarea/2) ceil(interrogationarea/2)],0);
        for jmask = miniy:step:maxiy %vertical loop
            nry=nry+1;
            for imask = minix:step:maxix % horizontal loop
                nrx=nrx+1;%used to determine the pos of the vector in resulting matrix
                if nrxreal < numelementsx
                    nrxreal=nrxreal+1;
                else
                    nrxreal=1;
                end
                %fehlerzeile:
                if average_mask_roi(round(jmask+interrogationarea/2),round(imask+interrogationarea/2)) >= amount_input_imgs/2
                    typevector(nry,nrxreal)=0;
                end
            end
        end
        xtable=xtable-ceil(interrogationarea/2);
        ytable=ytable-ceil(interrogationarea/2);

        xtable=xtable+xroi;
        ytable=ytable+yroi;
    end
    %% Write correlation matrices to the workspace
    %{
try
    counter=evalin('base','counter');
    counter=counter+1;
    assignin('base','counter',counter);
    all_matrices=evalin('base','all_matrices');
    all_matrices{end+1}=result_conv_ensemble;
    assignin('base','all_matrices',all_matrices);
    disp('appended matrix')
catch
    assignin('base','counter',1);
    all_matrices{1}=result_conv_ensemble;
    assignin('base','all_matrices',all_matrices);
    disp('created new matrix')
end
    %}
    correlation_map = permute(reshape(correlation_map, [size(xtable')]), [2 1 3])/corr_map_cnt;
    %clear Correlation map in masked area
    correlation_map(typevector==0) = 0;
end
warning(warning_state);



function [low, high] = intensity_limits(img, autolimit, minintens, maxintens)
% intensity limits for imadjust in PIVlab_preproc (same rule as piv.prepare_image):
% autolimit 1: from the image itself (stretchlim), otherwise the fixed limits minintens / maxintens.
% Images with a subtracted background and few particles must not be stretched: stretchlim then
% returns the noise range and the noise is stretched to full intensity.
if autolimit == 1
    if size(img,3)>1
        stretcher = stretchlim(rgb2gray(img));
    else
        stretcher = stretchlim(img);
    end
    low = stretcher(1);
    high = stretcher(2);
else
    low = minintens;
    high = maxintens;
end



function [xtable,ytable,utable, vtable] = peakfinding (result_conv_ensemble, mask, interrogationarea,minix,step,maxix,miniy,maxiy,SubPixOffset,ss1,subpixfinder)
minres = permute(repmat(squeeze(min(min(result_conv_ensemble))), [1, size(result_conv_ensemble, 1), size(result_conv_ensemble, 2)]), [2 3 1]);
deltares = permute(repmat(squeeze(max(max(result_conv_ensemble))-min(min(result_conv_ensemble))),[ 1, size(result_conv_ensemble, 1), size(result_conv_ensemble, 2)]), [2 3 1]);
result_conv_ensemble = ((result_conv_ensemble-minres)./deltares)*255;

%apply mask ---
if isempty (mask)==0
    ii = find(mask(ss1(round(interrogationarea/2+1), round(interrogationarea/2+1), :)));
    result_conv_ensemble(:,:, ii) = 0;
end

[y, x, z] = ind2sub(size(result_conv_ensemble), find(result_conv_ensemble==255));

% we need only one peak from each couple pictures
[z1, zi] = sort(z);
if isempty(z1) %no correlation peak in any window (e.g. images without particles): all vectors NaN
    x1 = zeros(0,1);
    y1 = x1;
    z1 = x1;
else
    dz1 = [z1(1); diff(z1)];
    i0 = find(dz1~=0);
    x1 = x(zi(i0));
    y1 = y(zi(i0));
    z1 = z(zi(i0));
end

xtable = repmat((minix:step:maxix)+interrogationarea/2, length(miniy:step:maxiy), 1);
ytable = repmat(((miniy:step:maxiy)+interrogationarea/2)', 1, length(minix:step:maxix));

if subpixfinder==1
    [vector] = SUBPIXGAUSS (result_conv_ensemble,interrogationarea, x1, y1, z1, SubPixOffset);
elseif subpixfinder==2
    [vector] = SUBPIX2DGAUSS (result_conv_ensemble,interrogationarea, x1, y1, z1, SubPixOffset);
end
vector = permute(reshape(vector, [size(xtable') 2]), [2 1 3]);

utable = vector(:,:,1);
vtable = vector(:,:,2);



function [vector] = SUBPIXGAUSS(result_conv, interrogationarea, x, y, z, SubPixOffset)
%was hat peak nr.1 für einen Durchmesser?
%figure;imagesc((1-im2bw(uint8(result_conv(:,:,155)),0.9)).*result_conv(:,:,101))
xi = find(~((x <= (size(result_conv,2)-1)) & (y <= (size(result_conv,1)-1)) & (x >= 2) & (y >= 2)));
x(xi) = [];
y(xi) = [];
z(xi) = [];
xmax = size(result_conv, 2);
vector = NaN(size(result_conv,3), 2);
if(numel(x)~=0)
    ip = sub2ind(size(result_conv), y, x, z);
    %the following 8 lines are copyright (c) 1998, Uri Shavit, Roi Gurka, Alex Liberzon, Technion ï¿½ Israel Institute of Technology
    %http://urapiv.wordpress.com
    f0 = log(result_conv(ip));
    f1 = log(result_conv(ip-1));
    f2 = log(result_conv(ip+1));
    peaky = y + (f1-f2)./(2*f1-4*f0+2*f2);
    f0 = log(result_conv(ip));
    f1 = log(result_conv(ip-xmax));
    f2 = log(result_conv(ip+xmax));
    peakx = x + (f1-f2)./(2*f1-4*f0+2*f2);

    SubpixelX=peakx-(interrogationarea/2)-SubPixOffset;
    SubpixelY=peaky-(interrogationarea/2)-SubPixOffset;
    vector(z, :) = [SubpixelX, SubpixelY];
end

function [vector] = SUBPIX2DGAUSS(result_conv, interrogationarea, x, y, z, SubPixOffset)
xi = find(~((x <= (size(result_conv,2)-1)) & (y <= (size(result_conv,1)-1)) & (x >= 2) & (y >= 2)));
x(xi) = [];
y(xi) = [];
z(xi) = [];
xmax = size(result_conv, 2);
vector = NaN(size(result_conv,3), 2);
if(numel(x)~=0)
    c10 = zeros(3,3, length(z));
    c01 = c10;
    c11 = c10;
    c20 = c10;
    c02 = c10;
    ip = sub2ind(size(result_conv), y, x, z);

    for i = -1:1
        for j = -1:1
            %following 15 lines based on
            %H. Nobach ï¿½ M. Honkanen (2005)
            %Two-dimensional Gaussian regression for sub-pixel displacement
            %estimation in particle image velocimetry or particle position
            %estimation in particle tracking velocimetry
            %Experiments in Fluids (2005) 38: 511ï¿½515
            c10(j+2,i+2, :) = i*log(result_conv(ip+xmax*i+j));
            c01(j+2,i+2, :) = j*log(result_conv(ip+xmax*i+j));
            c11(j+2,i+2, :) = i*j*log(result_conv(ip+xmax*i+j));
            c20(j+2,i+2, :) = (3*i^2-2)*log(result_conv(ip+xmax*i+j));
            c02(j+2,i+2, :) = (3*j^2-2)*log(result_conv(ip+xmax*i+j));
            %c00(j+2,i+2)=(5-3*i^2-3*j^2)*log(result_conv_norm(maxY+j, maxX+i));
        end
    end
    c10 = (1/6)*sum(sum(c10));
    c01 = (1/6)*sum(sum(c01));
    c11 = (1/4)*sum(sum(c11));
    c20 = (1/6)*sum(sum(c20));
    c02 = (1/6)*sum(sum(c02));
    %c00=(1/9)*sum(sum(c00));

    deltax = squeeze((c11.*c01-2*c10.*c02)./(4*c20.*c02-c11.^2));
    deltay = squeeze((c11.*c10-2*c01.*c20)./(4*c20.*c02-c11.^2));
    peakx = x+deltax;
    peaky = y+deltay;

    SubpixelX = peakx-(interrogationarea/2)-SubPixOffset;
    SubpixelY = peaky-(interrogationarea/2)-SubPixOffset;

    vector(z, :) = [SubpixelX, SubpixelY];
end
