function [xtable, ytable, utable, vtable, typevector, correlation_map, correlation_matrices, all_xy_tables, utable2, vtable2, uncertainty_map] = piv_FFTmulti(opts)
arguments
    opts.image1
    opts.image2
    opts.interrogationarea
    opts.step = []
    opts.subpixfinder = 1
    opts.mask_inpt = []
    opts.roi_inpt = []
    opts.passes = 1
    opts.int2 = []
    opts.int3 = []
    opts.int4 = []
    opts.imdeform = '*linear' % interpolation of image 2 in the window deformation, passes before the last one
    opts.imdeform_last_pass = '*spline' % the same in the last pass: linear interpolation shifts the result by up to 0.03 px
    opts.repeat = 0
    opts.mask_auto = 0
    opts.do_linear_correlation = 0
    opts.do_correlation_matrices = 0
    opts.repeat_last_pass = 0
    opts.delta_diff_min = 0.025
    opts.limit_peak_search_area = 1
    opts.compute_uncertainty = 0
    opts.use_gpu = 0 % 1: correlation and image deformation on the graphics card (Parallel Computing Toolbox)
    opts.show_warnings = 1 % 0: no messages about poor image data, no beep (not possible on a background worker)
end
% Note to myself: I have experimented with windowing functions and other enhancements found e.g. in PIVsuite. But they all perform worse (higher rmse and bias and less yield) than this code. Symmetric deformation also performs worse,
required_fields = {'image1', 'image2', 'interrogationarea'};
if ~all(isfield(opts, required_fields))
    error('piv:piv_FFTmulti:MissingRequiredInputs', ...
        'image1, image2, and interrogationarea must be provided as name-value arguments.')
end

image1 = opts.image1;
image2 = opts.image2;
interrogationarea = opts.interrogationarea;
if isempty(opts.step)
    step = interrogationarea / 2;
else
    step = opts.step;
end
subpixfinder = opts.subpixfinder;
mask_inpt = opts.mask_inpt;
roi_inpt = opts.roi_inpt;
passes = opts.passes;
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
imdeform = opts.imdeform;
repeat = opts.repeat;
mask_auto = opts.mask_auto;
do_linear_correlation = opts.do_linear_correlation;
do_correlation_matrices = opts.do_correlation_matrices;
repeat_last_pass = opts.repeat_last_pass;
delta_diff_min = opts.delta_diff_min;

%profile on
%this funtion performs the  PIV analysis.
limit_peak_search_area=opts.limit_peak_search_area; %new in 2.41: Default is to limit the peak search area in pass 2-4.
if repeat == 0
    convert_image_class_type = 'single'; % 'single', 'double': do the cross-correlation with single and not double precision. Saves 50% memory.
else %repeted correlation needs double as type
    convert_image_class_type = 'double';
end

warning_state = warning('off','all'); %MATLAB:log:logOfZero; restored at the end
if isempty(mask_inpt)
    mask_inpt=zeros(size(image1(:,:,1)),'logical');
end
if numel(roi_inpt)>0
    xroi=roi_inpt(1);
    yroi=roi_inpt(2);
    widthroi=roi_inpt(3);
    heightroi=roi_inpt(4);
    image1_roi = image1(yroi:yroi+heightroi,xroi:xroi+widthroi);
    image2_roi = image2(yroi:yroi+heightroi,xroi:xroi+widthroi);
    mask_inpt_roi = mask_inpt(yroi:yroi+heightroi,xroi:xroi+widthroi);
    % pixel 1 of the cut-out is image pixel xroi / yroi: image position = position in the cut-out + xroi-1
    xroi=xroi-1;
    yroi=yroi-1;
else
    xroi=0;
    yroi=0;
    image1_roi = image1;
    image2_roi = image2;
    mask_inpt_roi = mask_inpt;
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

if do_correlation_matrices==1
    correlation_matrices=cell(0);
end

% areas with only one grey value (e.g. a background that was set to black) give no vectors
window_sizes = [interrogationarea int2 int3 int4];
smallest = min(window_sizes(1:passes));
constant_areas = piv.constant_areas(image1_roi(:,:,1), smallest) || piv.constant_areas(image2_roi(:,:,1), smallest);

%% Convert image classes (if desired) to save RAM in the FFT correlation with huge images
image1_roi = convert_image_class(image1_roi, convert_image_class_type);
image2_roi = convert_image_class(image2_roi, convert_image_class_type);
% Pad to the first (largest) interrogationarea
pady = ceil(interrogationarea/2);
padx = ceil(interrogationarea/2);
image1_roi = padarray(image1_roi, [pady padx], min(min(image1_roi)));
image2_roi = padarray(image2_roi, [pady padx], min(min(image1_roi)));
mask_inpt_roi = padarray(mask_inpt_roi, [pady padx], 0);
image_roi_xs = (1:size(image2_roi,2))  - padx + xroi;
image_roi_ys = (1:size(image2_roi,1))' - pady + yroi;
mask = mask_inpt_roi;
use_gpu = opts.use_gpu == 1 && piv.gpu_available; % no supported graphics card: use the processor
if use_gpu
    image1_card = gpuArray(image1_roi);
    image2_card = gpuArray(image2_roi);
end

%% MAINLOOP
max_repetitions=6; %maximum amount of repetitions of the last pass
repetition=0;
%repeat_last_pass=0; %set in GUI: enable repetition of last pass
%delta_diff_min=0.025;  %set in GUI: the quality increase from one pass to the other should at least be this good. This is sort of the slope of the "quality"
delta_diff=1; %initialize with bad value
all_xy_tables=cell(passes,2);
utable2 = [];
vtable2 = [];
symmetric_deformation = 0; % 0 = asymmetric (deform B only), 1 = symmetric (deform A by -0.5*disp, B by +0.5*disp)
for multipass = 1:passes
    if multipass == passes
        imdeform = opts.imdeform_last_pass; %also used for the uncertainty
    end
    delta_diff=inf; %every pass runs at least once, also with a threshold (delta_diff_min) >= 1
    %this while loop will run at least once. when repeat_last_pass is 0, then the while loop will break after the first execution.
    while  delta_diff > delta_diff_min && repetition < max_repetitions
        if multipass == passes
            repetition=repetition+1; %repetitions are counted only after the last refinement pass finished.
        end
        do_pad = do_linear_correlation==1 && multipass==passes;

        if multipass > 1
            %multipass validation, smoothing
            utable_orig=utable;
            vtable_orig=vtable;
            [utable,vtable] = postproc.PIVlab_postproc( ...
                u=utable, v=vtable, valid_vel=[], do_stdev_check=1, stdthresh=8, ...
                do_local_median=1, neigh_thresh=5);
            maskedpoints=numel(find((typevector)==0));
            amountnans=numel(find(isnan(utable)))-maskedpoints;
            discarded=amountnans/(size(utable,1)*size(utable,2))*100;
            if multipass==2 %only display warning after first pass, because later passes are just the interpolation of the interpolation which isn't very informative
                display_warning_msg=[];
                serious_issue=0;
                if discarded > 33 && discarded < 75
                    display_warning_msg='Problematic';
                end
                if discarded >= 75 && discarded < 95
                    display_warning_msg='Very bad';
                    serious_issue=1;
                end
                if discarded >= 95
                    display_warning_msg='Catastrophic';
                    serious_issue=1;
                end
                if ~isempty (display_warning_msg) && opts.show_warnings
                    disp(['WARNING: ' display_warning_msg ' image data, interpass-validation discarded ' num2str(round(discarded)) '% of the vectors in pass nr. ' num2str(multipass) '!'])
                    disp('Here are some recommendations:')
                    disp(['Try increasing the Pass 1 interrogation area size to ' num2str(interrogationarea*2) ' pixels.'])
                    disp('Try to decrease the time delay within your image pair (e.g. reducing pulse separation or recording at higher frame rate).')
                    disp('Try to increase the brightness of your illumination.')
                    disp('Try to add more seeding to your flow.')
                    disp('Try to align the light sheet with your main flow direction.')
                    if serious_issue
                        beep on
                        beep
                        if ~isdeployed && desktop('-inuse') %no Command Window in matlab -batch / -nodesktop (usejava('desktop') is 0 in the R2026b desktop)
                            %#exclude commandwindow
                            commandwindow
                        end
                    end
                end
            end

            %replace nans
            try
                utable=misc.inpaint_nans(utable,4);
                vtable=misc.inpaint_nans(vtable,4);
                %smooth predictor
                if multipass < passes
                    utable = misc.smoothn(utable,4); %stronger smoothing for first passes
                    vtable = misc.smoothn(vtable,4);
                else
                    utable = misc.smoothn(utable); %weaker smoothing for last pass(nb: BEFORE the image deformation. So the output is not smoothed!)
                    vtable = misc.smoothn(vtable);
                end
            catch
                if opts.show_warnings
                    disp('Error: Could not validate vector data, too few valid vectors.')
                end
            end
        end

        if multipass==2
            interrogationarea = round(int2/2)*2;
            step = interrogationarea/2;
        end
        if multipass==3
            interrogationarea = round(int3/2)*2;
            step = interrogationarea/2;
        end
        if multipass==4
            interrogationarea = round(int4/2)*2;
            step = interrogationarea/2;
        end
        interrogationarea = uint32(interrogationarea);
        step = uint32(step);

        %bildkoordinaten neu errechnen:
        %roi=[];

        pady = ceil(interrogationarea/2);
        padx = ceil(interrogationarea/2);
        if multipass==1
            padx_orig = padx;
            pady_orig = pady;
        end

        miniy = 1 + pady_orig;
        minix = 1 + padx_orig;
        maxiy = step*idivide(size(image1_roi,1)-2*pady_orig,step) - (interrogationarea-1) + pady_orig; %statt size deltax von ROI nehmen
        maxix = step*idivide(size(image1_roi,2)-2*padx_orig,step) - (interrogationarea-1) + padx_orig;

        numelementsy = idivide(maxiy-miniy, step) + 1;
        numelementsx = idivide(maxix-minix, step) + 1;

        shift4centery = round((size(image1_roi,1)-maxiy-miniy-2*padx)/2);
        shift4centerx = round((size(image1_roi,2)-maxix-minix-2*padx)/2);
        %shift4center will be negative if in the unshifted case the left border is bigger than the right border. the vectormatrix is hence not centered on the image. the matrix cannot be shifted more towards the left border because then image2_crop would have a negative index. The only way to center the matrix would be to remove a column of vectors on the right side. but then we would have less data....
        miniy = miniy + max(shift4centery, 0);
        minix = minix + max(shift4centerx, 0);
        maxix = maxix + max(shift4centerx, 0);
        maxiy = maxiy + max(shift4centery, 0);

        %{
		%Improve masking?
		max_img_value=(max(image1_roi(:))+max(image2_roi(:)))/2;
		noise_mask1=rand(size(image1_roi))*max_img_value*0;
		noise_mask2=rand(size(image1_roi))*max_img_value*0;
		image1_roi(mask==1)=0;
		image2_roi(mask==1)=0;
		noise_mask1(mask==0)=0;
		noise_mask2(mask==0)=0;
		image1_roi=image1_roi+noise_mask1;
		image2_roi=image2_roi+noise_mask2;
		%keyboard
		disp('XXX')
        %}

        if (rem(interrogationarea,2) == 0) %for the subpixel displacement measurement
            interrogationarea_center = double(interrogationarea/2 + 1);
        else
            interrogationarea_center = double((interrogationarea+1)/2);
        end

        typevector = ones(numelementsy, numelementsx, 'single');
        if multipass == 1
            xtable = zeros(numelementsy,numelementsx, 'single');
            ytable = zeros(numelementsy,numelementsx, 'single');
            utable = zeros(numelementsy,numelementsx, 'single');
            vtable = zeros(numelementsy,numelementsx, 'single');
        end
        if multipass == passes
            utable2 = NaN(numelementsy, numelementsx, 'single');
            vtable2 = NaN(numelementsy, numelementsx, 'single');
        end
        xtable_old = xtable(1,:);
        ytable_old = ytable(:,1);
        xtable = single(repmat((minix:step:maxix)  + xroi - padx_orig + interrogationarea/2, numelementsy, 1));
        ytable = single(repmat((miniy:step:maxiy)' + yroi - pady_orig + interrogationarea/2, 1, numelementsx));
        all_xy_tables{multipass,1}=xtable;
        all_xy_tables{multipass,2}=ytable;
        if multipass > 1
            %xtable alt und neu geben koordinaten wo die vektoren herkommen.
            %d.h. u und v auf die gewÃ¯Â¿Â½nschte grÃ¯Â¿Â½Ã¯Â¿Â½e bringen+interpolieren
            try
                utable=interp2(xtable_old,ytable_old,utable,xtable,ytable,'*spline');
                vtable=interp2(xtable_old,ytable_old,vtable,xtable,ytable,'*spline');
            catch
                if opts.show_warnings
                    disp('Error: Most likely, your ROI is too small and/or the interrogation area too large.')
                end
                if opts.show_warnings && ~isdeployed && desktop('-inuse') %no Command Window in matlab -batch / -nodesktop (usejava('desktop') is 0 in the R2026b desktop)
                    %#exclude commandwindow
                    commandwindow
                end
                utable=zeros(size(xtable));
                vtable=zeros(size(xtable));
            end

            %add 1 line around image for border regions... linear extrap
            X = interp1(1:size(xtable,2), xtable(1,:), 0:size(xtable,2)+1, 'linear', 'extrap');
            Y = interp1(1:size(ytable,1), ytable(:,1), 0:size(ytable,1)+1, 'linear', 'extrap')';
            U = padarray(utable, [1,1], 'replicate'); %interesting portion of u
            V = padarray(vtable, [1,1], 'replicate'); % "" of v

            X1 = (X(1):1:X(end)-1);
            Y1 = (Y(1):1:Y(end)-1)';
            if use_gpu
                % piv.fft_pass_gpu does the image deformation
            elseif symmetric_deformation
                X2   = interp2(X,Y,U* 0.5,X1,Y1,'*linear') + repmat(X1,size(Y1,1),1);
                Y2   = interp2(X,Y,V* 0.5,X1,Y1,'*linear') + repmat(Y1,1,size(X1,2));
                X2_2 = interp2(X,Y,U*-0.5,X1,Y1,'*linear') + repmat(X1,size(Y1,1),1);
                Y2_2 = interp2(X,Y,V*-0.5,X1,Y1,'*linear') + repmat(Y1,1,size(X1,2));
            else
                X2 = interp2(X,Y,U,X1,Y1,'*linear') + repmat(X1,size(Y1,1),1);
                Y2 = interp2(X,Y,V,X1,Y1,'*linear') + repmat(Y1,1,size(X1,2));
            end
        end
        masked_xs = (minix:step:maxix) + round(interrogationarea/2);
        masked_ys = (miniy:step:maxiy) + round(interrogationarea/2);
        typevector(mask(masked_ys, masked_xs)) = 0;
        if use_gpu
            card = struct('ia', double(interrogationarea), 'step', double(step), 'ny', double(numelementsy), 'nx', double(numelementsx), ...
                'first_y', double(miniy), 'first_x', double(minix), 'u', [], 'v', [], 'do_pad', do_pad, ...
                'repeat', repeat == 1 && multipass == passes, 'mask_auto', mask_auto, 'limit_peak_search_area', limit_peak_search_area, ...
                'subpixfinder', subpixfinder, 'first_pass', multipass == 1, 'last_pass', multipass == passes, ...
                'want_planes', do_correlation_matrices == 1, 'constant_areas', constant_areas, 'masked', mask(masked_ys, masked_xs));
            image2_enlarged = [];
            if multipass > 1
                card.u = U;
                card.v = V;
                if strcmp(imdeform, '*spline')
                    image2_enlarged = piv.enlarge_image(image2_card);
                end
            end
            [vector, vector2, correlation_map, result_conv_card] = piv.fft_pass_gpu(image1_card, image2_card, image2_enlarged, card);
        else
            % interpolate image2_roi (and image1_roi when symmetric_deformation is enabled)
            if multipass == 1
                image2_crop_i1 = image2_roi(miniy:maxiy+interrogationarea-1, minix:maxix+interrogationarea-1);
                if symmetric_deformation
                    image1_crop_i1 = image1_roi(miniy:maxiy+interrogationarea-1, minix:maxix+interrogationarea-1);
                end
            else
                image2_enlarged = [];
                if strcmp(imdeform, '*spline')
                    image2_enlarged = piv.enlarge_image(image2_roi); % as accurate as spline, but faster
                end
                image2_crop_i1 = deform_image(image_roi_xs,image_roi_ys,image2_roi,image2_enlarged,X2,  Y2,  imdeform);
                if symmetric_deformation
                    image1_crop_i1 = interp2(image_roi_xs,image_roi_ys,image1_roi,X2_2,Y2_2,imdeform);
                end
            end
            N = double(numelementsx * numelementsy);
            repeat_correlation = repeat == 1 && multipass == passes;
            result_conv = []; % all correlation matrices: only kept in memory if they are needed
            if repeat_correlation || do_correlation_matrices
                result_conv = zeros([interrogationarea, interrogationarea, N], convert_image_class_type);
            end
            masked_vectors = reshape(mask(masked_ys, masked_xs), 1, []);
            peak_search = prepare_peak_search(double(interrogationarea), interrogationarea_center, multipass == 1, multipass == passes, ...
                mask_auto, limit_peak_search_area, subpixfinder, do_correlation_matrices, convert_image_class_type);
            vector = NaN(N, 2, 'single');
            vector2 = vector;
            correlation_map = zeros([numelementsy, numelementsx], convert_image_class_type);
            % BATCHSIZE: so many interrogation areas at once. About 0.4 MB per array in single precision fits into the
            % cache of the processor. With larger arrays, parallel workers slow each other down, because they share the
            % memory bandwidth. The last batch always starts at a multiple of 200, and BATCHSIZE is a divisor of 200:
            % the rounding of fft2 depends on the size of the last batch, so this keeps the results identical to
            % earlier releases (which had a BATCHSIZE of 200).
            BATCHSIZE = [5 10 25 50 100 200];
            BATCHSIZE = BATCHSIZE(max(1, nnz(BATCHSIZE * double(interrogationarea)^2 <= 1.2e5)));
            last_batch = floor(N/200) * 200;
            image1_cut = zeros([interrogationarea interrogationarea BATCHSIZE], convert_image_class_type);
            image2_cut = zeros([interrogationarea interrogationarea BATCHSIZE], convert_image_class_type);
            keep_all_images_in_memory=0; %keep all sub images in memory for later experiments or tests.
            if keep_all_images_in_memory
                all_sub_images_1 = zeros([interrogationarea, interrogationarea, N], convert_image_class_type); %#ok<UNRCH> %if desired: keep all matrices in memory
                all_sub_images_2 = all_sub_images_1; %if desired: keep all matrices in memory
            end
            for batch_offset = [0:BATCHSIZE:last_batch-1, last_batch(last_batch < N)]
                batch_len = BATCHSIZE;
                if batch_offset == last_batch
                    batch_len = N-last_batch;
                    image1_cut = zeros([interrogationarea interrogationarea batch_len], convert_image_class_type);
                    image2_cut = image1_cut;
                end
                % Divide images into overlapping subimages of fixed size
                for i = 1:batch_len
                    x = floor((double(batch_offset+i)-1) / double(numelementsy)) + 1; % faster than ind2sub, same numbers
                    y = double(batch_offset+i) - (x-1) * double(numelementsy);
                    xs = (1:interrogationarea) + (x-1) * step;
                    ys = (1:interrogationarea) + (y-1) * step;
                    if symmetric_deformation
                        image1_cut(:,:,i) = image1_crop_i1(ys, xs);
                    else
                        image1_cut(:,:,i) = image1_roi(miniy-1+ys, minix-1+xs);
                    end
                    image2_cut(:,:,i) = image2_crop_i1(ys, xs);
                end
                % Calculate correlation strength on the last pass
                if multipass == passes
                    correlation_map(batch_offset+(1:batch_len)) = calculate_correlation_map(image1_cut, image2_cut);
                end
                % Do 2D FFT
                batch = batch_offset+(1:batch_len);
                result_conv_batch = do_correlations(image1_cut, image2_cut, do_pad, interrogationarea, constant_areas);
                % Find the peaks right here, while the matrices are still in the cache of the processor
                if ~repeat_correlation
                    [vector(batch,:), vector2(batch,:), result_conv_batch] = find_peaks(result_conv_batch, masked_vectors(batch), peak_search);
                end
                if ~isempty(result_conv)
                    result_conv(:,:,batch) = result_conv_batch;
                end
                if keep_all_images_in_memory
                    all_sub_images_1(:,:,batch_offset+(1:batch_len))= image1_cut; %#ok<UNRCH> %if desired: keep all matrices in memory
                    all_sub_images_2(:,:,batch_offset+(1:batch_len))= image2_cut;%if desired: keep all matrices in memory
                end
            end
            %% repeated correlation
            if repeat_correlation
                ms = round(double(step)/4); %multishift parameter so groÃ wie viertel int window
                %% Shift left bot
                if multipass == 1
                    image2_crop_i1 = image2_roi(miniy+ms:maxiy+interrogationarea-1+ms, minix-ms:maxix+interrogationarea-1-ms);
                else
                    image2_crop_i1 = deform_image(image_roi_xs,image_roi_ys,image2_roi,image2_enlarged,X2-ms,Y2+ms,imdeform); %linear is 3x faster and looks ok...
                end
                for ix = 1:numelementsx
                    for iy = 1:numelementsy
                        l = iy + numelementsy * (ix-1);
                        xs = (1:interrogationarea) + (ix-1) * step;
                        ys = (1:interrogationarea) + (iy-1) * step;
                        image1_cut(:,:,l) = image1_roi(miniy-1+ys+ms, minix-1+xs-ms);
                        image2_cut(:,:,l) = image2_crop_i1(ys, xs);
                    end
                end
                result_convB = do_correlations(image1_cut, image2_cut, do_pad, interrogationarea, constant_areas);
                %figure;imagesc(image1_cut(:,:,100));colormap('gray');figure;imagesc(image2_cut(:,:,100));colormap('gray')
                %% Shift right bot
                if multipass == 1
                    image2_crop_i1 = image2_roi(miniy+ms:maxiy+interrogationarea-1+ms, minix+ms:maxix+interrogationarea-1+ms);
                else
                    image2_crop_i1 = deform_image(image_roi_xs,image_roi_ys,image2_roi,image2_enlarged,X2+ms,Y2+ms,imdeform); %linear is 3x faster and looks ok...
                end
                for ix = 1:numelementsx
                    for iy = 1:numelementsy
                        l = iy + numelementsy * (ix-1);
                        xs = (1:interrogationarea) + (ix-1) * step;
                        ys = (1:interrogationarea) + (iy-1) * step;
                        image1_cut(:,:,l) = image1_roi(miniy-1+ys+ms, minix-1+xs+ms);
                        image2_cut(:,:,l) = image2_crop_i1(ys, xs);
                    end
                end
                result_convC = do_correlations(image1_cut, image2_cut, do_pad, interrogationarea, constant_areas);
                %% Shift left top
                if multipass == 1
                    image2_crop_i1 = image2_roi(miniy-ms:maxiy+interrogationarea-1-ms, minix-ms:maxix+interrogationarea-1-ms);
                else
                    image2_crop_i1 = deform_image(image_roi_xs,image_roi_ys,image2_roi,image2_enlarged,X2-ms,Y2-ms,imdeform); %linear is 3x faster and looks ok...
                end
                for ix = 1:numelementsx
                    for iy = 1:numelementsy
                        l = iy + numelementsy * (ix-1);
                        xs = (1:interrogationarea) + (ix-1) * step;
                        ys = (1:interrogationarea) + (iy-1) * step;
                        image1_cut(:,:,l) = image1_roi(miniy-1+ys-ms, minix-1+xs-ms);
                        image2_cut(:,:,l) = image2_crop_i1(ys, xs);
                    end
                end
                result_convD = do_correlations(image1_cut, image2_cut, do_pad, interrogationarea, constant_areas);
                %% Shift right top
                if multipass == 1
                    image2_crop_i1 = image2_roi(miniy-ms:maxiy+interrogationarea-1-ms, minix+ms:maxix+interrogationarea-1+ms);
                else
                    image2_crop_i1 = deform_image(image_roi_xs,image_roi_ys,image2_roi,image2_enlarged,X2+ms,Y2-ms,imdeform); %linear is 3x faster and looks ok...
                end
                for ix = 1:numelementsx
                    for iy = 1:numelementsy
                        l = iy + numelementsy * (ix-1);
                        xs = (1:interrogationarea) + (ix-1) * step;
                        ys = (1:interrogationarea) + (iy-1) * step;
                        image1_cut(:,:,l) = image1_roi(miniy-1+ys-ms, minix-1+xs+ms);
                        image2_cut(:,:,l) = image2_crop_i1(ys, xs);
                    end
                end
                result_convE = do_correlations(image1_cut, image2_cut, do_pad, interrogationarea, constant_areas);
                %% Combine results
                result_conv = result_conv.*result_convB.*result_convC.*result_convD.*result_convE;
                for batch_offset = 0:BATCHSIZE:N-1
                    batch = batch_offset+1 : min(batch_offset+BATCHSIZE, N);
                    [vector(batch,:), vector2(batch,:), result_conv(:,:,batch)] = find_peaks(result_conv(:,:,batch), masked_vectors(batch), peak_search);
                end
            end
            if multipass == passes
                correlation_map(mask(masked_ys, masked_xs)) = 0;
            end
            vector = reshape(vector, [size(xtable) 2]);
            vector2 = reshape(vector2, [size(xtable) 2]);
        end

        utable = utable + vector(:,:,1);
        vtable = vtable + vector(:,:,2);

        if multipass == passes
            utable2 = (utable - vector(:,:,1)) + vector2(:,:,1);
            vtable2 = (vtable - vector(:,:,2)) + vector2(:,:,2);
        end

        %compare result to previous pass, do extra passes when delta is not around zero.
        if repetition > 1 %only then we'll have an utable with the same dimension
            deltau=abs(utable_orig-utable);
            deltav=abs(vtable_orig-vtable);
        else
            deltau=0;
            deltav=0;
            old_mean_delta=1;
        end
        mean_delta=mean(deltau(:)+deltav(:),'omitnan');
        delta_diff=abs(old_mean_delta-mean_delta);%/abs(mean_delta) %0 --> no improvement, 1 --> 100% improvement
        old_mean_delta=mean_delta;

        if multipass < passes %don't do a repetition when not in the last refining pass.
            break
        end
        if repeat_last_pass==0 %let the while loop only run once when repeat_last_pass is disabled.
            break
        end
    end
    if do_correlation_matrices
        if use_gpu
            correlation_matrices{multipass}=result_conv_card;
        else % passes > 1: the matrix before the restriction of the peak search area (the peak was searched in its centre)
            correlation_matrices{multipass}=result_conv;
        end
    else
        correlation_matrices=[];
    end
end

%% Uncertainty from fully-deformed sub-images (Sciacchitano et al. 2013)
% Computes the particle-image disparity map: the RMS spread of individual
% particle displacements around the per-window mean, in pixels.
% The output is a combined indicator with two distinct physical meanings:
%   - In regions with few particles, noise or out-of-plane loss: genuine
%     measurement uncertainty (the vector may be wrong).
%   - Near shear layers, gradients or vortex cores: sub-window velocity
%     non-uniformity (the vector is correct but represents a spatial average
%     over a region where the flow varies). High values there are a spatial
%     resolution warning, not a measurement error.
% Both cases are useful diagnostically. The method and formula follow
% Sciacchitano, Wieneke & Scarano (2013) Meas. Sci. Technol. 24 045302.
% Code adapted from the MATLAB package by Dr. A. Sciacchitano (TU Delft,
% The Netherlands), released July 2016, available at:
%   http://piv.de/uncertainty/?page_id=221
% Reference: Sciacchitano A, Wieneke B and Scarano F (2013),
%   PIV uncertainty quantification by image matching,
%   Meas. Sci. Technol. 24 045302. DOI: 10.1088/0957-0233/24/4/045302
compute_uncertainty = opts.compute_uncertainty;
if compute_uncertainty
    fprintf('Computing uncertainty map...: ')
    tic_unc = tic;
    X_u  = interp1(1:size(xtable,2), xtable(1,:), 0:size(xtable,2)+1, 'linear', 'extrap');
    Y_u  = interp1(1:size(ytable,1), ytable(:,1), 0:size(ytable,1)+1, 'linear', 'extrap')';
    % Replace NaN vectors (failed correlations) with zero before spline deformation;
    % NaN propagates through spline and renders the whole deformed image invalid.
    utable_u = utable;
	utable_u = misc.inpaint_nans(utable_u);
    vtable_u = vtable;
    vtable_u = misc.inpaint_nans(vtable_u);

    U_u  = padarray(utable_u, [1,1], 'replicate');
    V_u  = padarray(vtable_u, [1,1], 'replicate');
    X1_u = (X_u(1):1:X_u(end)-1);
    Y1_u = (Y_u(1):1:Y_u(end)-1)';
    uncert_interpol='*spline';
    if symmetric_deformation
        X2_u   = interp2(X_u,Y_u,U_u* 0.5,X1_u,Y1_u,uncert_interpol) + repmat(X1_u,size(Y1_u,1),1);
        Y2_u   = interp2(X_u,Y_u,V_u* 0.5,X1_u,Y1_u,uncert_interpol) + repmat(Y1_u,1,size(X1_u,2));
        X2_2_u = interp2(X_u,Y_u,U_u*-0.5,X1_u,Y1_u,uncert_interpol) + repmat(X1_u,size(Y1_u,1),1);
        Y2_2_u = interp2(X_u,Y_u,V_u*-0.5,X1_u,Y1_u,uncert_interpol) + repmat(Y1_u,1,size(X1_u,2));
        im1_unc = interp2(image_roi_xs,image_roi_ys,image1_roi,X2_2_u,Y2_2_u,imdeform);
    else
        X2_u = interp2(X_u,Y_u,U_u,X1_u,Y1_u,uncert_interpol) + repmat(X1_u,size(Y1_u,1),1);
        Y2_u = interp2(X_u,Y_u,V_u,X1_u,Y1_u,uncert_interpol) + repmat(Y1_u,1,size(X1_u,2));
        [X1_u_grid, Y1_u_grid] = meshgrid(X1_u, Y1_u);
        im1_unc = interp2(image_roi_xs,image_roi_ys,double(image1_roi),X1_u_grid,Y1_u_grid,imdeform,0);
    end
    im2_unc = interp2(image_roi_xs, image_roi_ys, image2_roi, X2_u, Y2_u, imdeform, 0);

    % Full-image disparity computation (Wieneke / Sciacchitano 2013)
    [xd, yd, ~, peaks_unc] = uncertainty.disparity(double(im1_unc), double(im2_unc), 1, 'sqrt');

    % Per-window aggregation with Gaussian weighting
    % ws must be odd; use interrogationarea if already odd, otherwise add 1
    ws_odd   = double(interrogationarea) + mod(double(interrogationarea)+1, 2);
    % Convert PIV grid from full-image coordinates to 1-based pixel indices
    % into im1_unc/im2_unc. X1_u(1)/Y1_u(1) is the full-image coordinate of
    % pixel (1,1) in those images. Without ROI X1_u(1)~1 so this is a no-op.
    grdx_unc = double(xtable(1,:)) - X1_u(1) + 1;
    grdy_unc = double(ytable(:,1)) - Y1_u(1) + 1;
    [extot, ~, ~, ~, ~] = uncertainty.error_window(xd, peaks_unc, grdx_unc, grdy_unc, ws_odd, 1, 'gauss', []);
    [eytot, ~, ~, ~, ~] = uncertainty.error_window(yd, peaks_unc, grdx_unc, grdy_unc, ws_odd, 1, 'gauss', []);
    uncertainty_map = single(sqrt(extot.^2 + eytot.^2));
    fprintf([num2str(toc(tic_unc), '%4.2f') ' s.\n'])
else
    uncertainty_map = [];
end
warning(warning_state);


end

%%{
function [vector, sigma] = SUBPIXGAUSS(result_conv, interrogationarea_center, x, y, z)
xi = find(~((x <= (size(result_conv,2)-1)) & (y <= (size(result_conv,1)-1)) & (x >= 2) & (y >= 2)));
x(xi) = [];
y(xi) = [];
z(xi) = [];
xmax = size(result_conv, 2);
vector = NaN(size(result_conv,3), 2);
sigma  = NaN(size(result_conv,3), 1);
if(numel(x)~=0)
    ip = sub2ind(size(result_conv), y, x, z);
    %the following 8 lines are copyright (c) 1998, Uri Shavit, Roi Gurka, Alex Liberzon, Technion Ã¯Â¿Â½ Israel Institute of Technology
    %http://urapiv.wordpress.com
    f0 = log(result_conv(ip));
    f1 = log(result_conv(ip-1));
    f2 = log(result_conv(ip+1));
    peaky = y + (f1-f2)./(2*f1-4*f0+2*f2);
    sigma(z) = real(sqrt(-2 ./ (2*f1-4*f0+2*f2)));
    f0 = log(result_conv(ip));
    f1 = log(result_conv(ip-xmax));
    f2 = log(result_conv(ip+xmax));
    peakx = x + (f1-f2)./(2*f1-4*f0+2*f2);

    SubpixelX = peakx - interrogationarea_center;
    SubpixelY = peaky - interrogationarea_center;
    vector(z, :) = [SubpixelX, SubpixelY];
    max_displace=size(result_conv,1)/2;
    vector(vector > max_displace)=nan;
end
end

function [peakx, peaky] = multispot_SUBPIXGAUSS(image_data, x, y, z)
%{
xi = find(~((x <= (size(image_data,2)-1)) & (y <= (size(image_data,1)-1)) & (x >= 2) & (y >= 2)));
x(xi) = [];
y(xi) = [];
z(xi) = [];
%}
xmax = size(image_data, 2);
if(numel(x)~=0)
    ip = sub2ind(size(image_data), y, x, z);
    %the following 8 lines are copyright (c) 1998, Uri Shavit, Roi Gurka, Alex Liberzon, Technion Ã¯Â¿Â½ Israel Institute of Technology
    %http://urapiv.wordpress.com
    f0 = log(image_data(ip));
    f1 = log(image_data(ip-1));
    f2 = log(image_data(ip+1));
    peaky = y + (f1-f2)./(2*f1-4*f0+2*f2);
    f0 = log(image_data(ip));
    f1 = log(image_data(ip-xmax));
    f2 = log(image_data(ip+xmax));
    peakx = x + (f1-f2)./(2*f1-4*f0+2*f2);
end
end
%}

function [vector, sigma] = SUBPIX2DGAUSS(result_conv, interrogationarea_center, x, y, z)
xi = find(~((x <= (size(result_conv,2)-1)) & (y <= (size(result_conv,1)-1)) & (x >= 2) & (y >= 2)));
x(xi) = [];
y(xi) = [];
z(xi) = [];
xmax = size(result_conv, 2);
vector = NaN(size(result_conv,3), 2);
sigma  = NaN(size(result_conv,3), 1);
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
            %H. Nobach Ã¯Â¿Â½ M. Honkanen (2005)
            %Two-dimensional Gaussian regression for sub-pixel displacement
            %estimation in particle image velocimetry or particle position
            %estimation in particle tracking velocimetry
            %Experiments in Fluids (2005) 38: 511Ã¯Â¿Â½515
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

    SubpixelX = peakx - interrogationarea_center;
    SubpixelY = peaky - interrogationarea_center;

    vector(z, :) = [SubpixelX, SubpixelY];
    max_displace=size(result_conv,1)/2;
    vector(vector > max_displace)=nan;

    sx = real(sqrt(-1 ./ (2*squeeze(c20))));
    sy = real(sqrt(-1 ./ (2*squeeze(c02))));
    sigma(z) = max(sx, sy);
end
end


function out = convert_image_class(in,type)
if strcmp(type,'double')
    out=im2double(in);
elseif strcmp(type,'single')
    out=im2single(in);
elseif strcmp(type,'uint8')
    out=im2uint8(in);
elseif strcmp(type,'uint16')
    out=im2uint16(in);
end
end

%{
%Problem ist nicht das subpixel-finden. Sondern das integer-finden.....
function [vector] = SUBPIXCENTROID(result_conv, interrogationarea_center, x, y, z)
%was hat peak nr.1 fÃ¼r einen Durchmesser?
%figure;imagesc((1-im2bw(uint8(result_conv(:,:,155)),0.9)).*result_conv(:,:,101))
xi = find(~((x <= (size(result_conv,2)-1)) & (y <= (size(result_conv,1)-1)) & (x >= 2) & (y >= 2)));
x(xi) = [];
y(xi) = [];
z(xi) = [];
xmax = size(result_conv, 2);
vector = NaN(size(result_conv,3), 2);
if(numel(x)~=0)
    ip = sub2ind(size(result_conv), y, x, z);
    
    %%william
    %peak location
   
    for i=1:size(x,1)
try
        mask=im2bw(uint8(result_conv(:,:,i)),0.98);
        marker=false(size(mask));
        marker(y(i),x(i))=true;
        binary_mask = imreconstruct(marker,mask);
        grayscale_peak_only=result_conv(:,:,i).*binary_mask;
        s = regionprops(binary_mask,grayscale_peak_only,{'Centroid','WeightedCentroid'});
        if size(s,1)~=0
        SubpixelX= s.WeightedCentroid(1);
        SubpixelY= s.WeightedCentroid(2);
        SubpixelX= s.Centroid(1);
        SubpixelY= s.Centroid(2);
        else
            SubpixelX= nan;
            SubpixelY= nan
        end
        vector(i, :) = [SubpixelX-interrogationarea_center, SubpixelY-interrogationarea_center];
catch
    keyboard
end

    end
end
%}


%% Settings and index tables for find_peaks, they are the same for all matrices of a pass
function p = prepare_peak_search(ia, center, first_pass, last_pass, mask_auto, limit_peak_search_area, subpixfinder, want_planes, type)
p = struct('ia', ia, 'center', center, 'first_pass', first_pass, 'last_pass', last_pass, 'subpixfinder', subpixfinder, 'want_planes', want_planes);
[x, y] = meshgrid(1:ia, 1:ia);
p.x = x(:);
p.y = y(:);
p.border = find(p.x == 1 | p.x == ia | p.y == 1 | p.y == ia);
p.neighbours = reshape((-1:1)' + (-1:1)*ia, [], 1); % 3 x 3 points around a peak

%% weights for the search of peak 1
p.weight = []; % passes > 1: ia^2 x 1, empty: no weights
p.center_points = []; % pass 1: the 3 x 3 points in the center, empty: no weights
if first_pass
    if mask_auto == 1
        %das zentrum der Matrize (3x3) mit dem mittelwert ersetzen = Keine Autokorrelation
        h = fspecial('gaussian', 3, 1.5);
        h = h/h(2,2);
        p.center_weight = 1-h(:);
        p.center_points = p.neighbours + center + (center-1)*ia;
    end
elseif limit_peak_search_area == 1 && floor(ia/3) >= 3
    %limiting the peak search are in later passes makes sense: Earlier
    %passes use larger interrogation windows. They are therefore
    %statistically more significant, and it is more likely, that the
    %estimated displacement is correct. If we limit the maximum acceptable
    %deviation from this initial guess in later passes, then the result is
    %generally more likely to be correct.
    %if the interrogation area becomes too small, then further limiting of the search area doesnt make sense, because the peak may become as big as the search area
    if mask_auto == 1 %more restricted when "disable autocorrelation" is enabled
        sizeones = 4;
    else %less restrictive for standard correlation settings
        sizeones = floor(ia/3);
    end
    weight = zeros(ia, type);
    weight(center + (-sizeones:sizeones), center + (-sizeones:sizeones)) = fspecial('disk', sizeones);
    weight = weight / max(weight(:));
    p.weight = weight(:);
    p.inside = find(p.weight ~= 0); % never contains pixel 1 (the corner)
    p.weight_inside = p.weight(p.inside);
end

%% discs around peak 1 for the suppression before the search of peak 2, see find_second_peak
p.radii = [6 8 12];
for k = numel(p.radii):-1:1
    r = p.radii(k);
    [dx, dy] = meshgrid(-r:r);
    r2 = dx.^2 + dy.^2;
    in_disc = r2 <= r^2;
    p.disc{k} = dy(in_disc) + dx(in_disc) * ia; % linear index relative to peak 1
    p.disc_r2{k} = r2(in_disc);
end
end


%% Displacement of the first and the second correlation peak
function [vector, vector2, planes] = find_peaks(planes, masked, p)
% planes: correlation matrices (ia x ia x n). masked: true for masked vectors (1 x n). p: from prepare_peak_search
% vector, vector2: n x 2, NaN if there is no peak. vector2 only in the last pass.
% The planes are returned scaled to 0...255 if p.want_planes, without the restriction of the peak search area.
%
% This is called for a small number of matrices at once, so that everything fits into the cache of the processor.
% The sub-pixel fit uses only the 3 x 3 points around a peak, so (except pass 1) only these are scaled to 0...255.
[ia, ~, n] = size(planes);
C = reshape(planes, ia^2, n);
vector2 = NaN(n, 2);

%% peak 1
if p.first_pass
    if ~isempty(p.center_points)
        C(p.center_points,:) = C(p.center_points,:) .* p.center_weight;
    end
    lowest = min(C, [], 1);
    height = max(C, [], 1) - lowest;
    C = (C - lowest) ./ height * 255;
    [~, peak] = max(C, [], 1);
    fit_planes = C;
else
    if isempty(p.weight)
        lowest = min(C, [], 1);
        [height, peak] = max(C - lowest, [], 1);
    else
        % search in the middle, average correlation value in the remaining space
        average = reshape(mean(planes, 1:2), 1, n);
        S = C(p.inside,:) .* p.weight_inside + average .* (1-p.weight_inside);
        lowest = min(min(S, [], 1), average);
        [height, peak] = max(S - lowest, [], 1);
        peak = p.inside(peak)';
        remaining = average - lowest;
        peak(remaining >= height) = 1; % nothing in the middle is higher than the average
        height = max(height, remaining);
    end
end
found = find(height > 0 & isfinite(height) & ~masked);
peak = reshape(peak(found), 1, []);
if ~p.first_pass
    [points, k] = points_around(peak, found, p);
    values = C(points);
    if ~isempty(p.weight)
        weight = p.weight(p.neighbours + peak(k));
        values = values .* weight + average(found(k)) .* (1-weight);
    end
    fit_planes = C;
    fit_planes(points) = (values - lowest(found(k))) ./ height(found(k)) * 255;
end
[vector, sigma] = fit_peaks(fit_planes, peak, found, p);

%% peak 2: search in the unrestricted matrix, so that limit_peak_search_area does not also restrict the second peak
if p.last_pass
    if p.first_pass % not restricted and already scaled
        [peak2, found2] = find_second_peak(C, peak, found, sigma(found), p);
    else
        lowest = min(C, [], 1);
        height = max(C, [], 1) - lowest;
        [peak2, found2] = find_second_peak(C - lowest, peak, found, sigma(found), p);
        [points, k] = points_around(peak2, found2, p);
        fit_planes(points) = (C(points) - lowest(found2(k))) ./ height(found2(k)) * 255;
    end
    vector2 = fit_peaks(fit_planes, peak2, found2, p);
end

if p.want_planes
    if ~p.first_pass
        lowest = min(C, [], 1);
        C = (C - lowest) ./ (max(C, [], 1) - lowest) * 255;
    end
    C(:, masked) = 0;
    planes = reshape(C, ia, ia, n);
end
end


%% Linear index of the 3 x 3 points around the peaks (one column per peak). k: the peaks that are not at the border
function [points, k] = points_around(peak, plane_nr, p)
k = find(p.x(peak) > 1 & p.x(peak) < p.ia & p.y(peak) > 1 & p.y(peak) < p.ia);
k = reshape(k, 1, []); % also 1 x 0 if there is only one peak and it is at the border (find returns 0 x 0)
points = p.neighbours + peak(k) + (plane_nr(k)-1)*p.ia^2;
end


%% Sub-pixel displacement of the peaks
function [vector, sigma] = fit_peaks(planes, peak, plane_nr, p)
planes = reshape(planes, p.ia, p.ia, []);
if p.subpixfinder==1
    [vector, sigma] = SUBPIXGAUSS(planes, p.center, p.x(peak), p.y(peak), plane_nr(:));
elseif p.subpixfinder==2
    [vector, sigma] = SUBPIX2DGAUSS(planes, p.center, p.x(peak), p.y(peak), plane_nr(:));
end
end


%% Position of the second correlation peak
function [peak2, plane_nr2] = find_second_peak(C, peak1, plane_nr, sigma, p)
% C: correlation matrices (ia^2 x n), lowest value 0. Peak 1 (linear index peak1 in the matrices plane_nr, width sigma)
% is suppressed with a Gaussian, 1-exp(-r^2/(2*sigma^2)), then the maximum is searched again.
%
% Peak 2 is always >= 3*sigma from peak 1, there the suppression is so weak that it has no effect on the sub-pixel
% fit. So the fit can use the original matrix.
%
% Further than 6*sigma from peak 1, the suppression factor is exactly 1 in single precision. So for speed, only a disc
% around peak 1 is multiplied. There are some fixed disc sizes, all other matrices are multiplied completely.
sigma = double(sigma(:));
sigma(~isfinite(sigma) | sigma <= 0) = floor(p.ia/2 - 1) / 3;
two_s2 = 2 * sigma'.^2;
x1 = p.x(peak1);
y1 = p.y(peak1);

disc_nr = zeros(numel(peak1), 1); % 0: no disc is suitable, or it is not completely inside the matrix
for k = numel(p.radii):-1:1
    r = p.radii(k);
    disc_nr(6*sigma <= r & y1 > r & y1 <= p.ia-r & x1 > r & x1 <= p.ia-r) = k;
end
for k = 0:numel(p.radii)
    i = find(disc_nr == k)';
    if isempty(i)
        continue
    end
    if k == 0
        C(:,plane_nr(i)) = C(:,plane_nr(i)) .* (1 - exp(-((p.y - y1(i)').^2 + (p.x - x1(i)').^2) ./ two_s2(i)));
    else
        pixels = p.disc{k} + peak1(i) + (plane_nr(i)-1)*p.ia^2;
        C(pixels) = C(pixels) .* (1 - exp(-p.disc_r2{k} ./ two_s2(i)));
    end
end
if ~p.first_pass
    C(p.border,:) = 0; % the sub-pixel fit needs all neighbours
end
[value, peak2] = max(C, [], 1);
plane_nr2 = plane_nr(value(plane_nr) > 0); % matrices without a peak 1 (e.g. masked) have no peak 2
peak2 = peak2(plane_nr2);
end


%% Pad each image in a stack of images with the mean image value
function padded_image = meanzeropad(image, padsize)
% Subtract mean to avoid high frequencies at border of correlation
try
    image = image - mean(image, [1 2]);
catch %old Matlab release
    image_mean = zeros(size(image));
    for oldmatlab = 1:size(image,3)
        image_mean(:,:,oldmatlab) = mean(mean(image(:,:,oldmatlab)));
    end
    image = image - image_mean;
end
% Padding (faster than padarray) to get the linear correlation
padded_image = [image zeros(size(image,1),padsize-1,size(image,3)); zeros(padsize-1,size(image,1)+padsize-1,size(image,3))];
end

%% Correlate two stacks of images using FFT-based convolution
function result_conv = do_correlations(image1_cut, image2_cut, do_pad, padsize, constant_areas)
orig_size = size(image1_cut);
if constant_areas
    image1_cut = piv.clear_constant_windows(image1_cut, image2_cut);
end
if do_pad
    % pad and subtract mean to avoid high frequencies at border of correlation
    image1_cut = meanzeropad(image1_cut, padsize);
    image2_cut = meanzeropad(image2_cut, padsize);
end
% 2D FFT to calculate correlation matrix
result_conv = real(ifft2(conj(fft2(image1_cut)).*fft2(image2_cut)));
result_conv = fftshift(fftshift(result_conv, 1), 2);
if do_pad
    % cropping of correlation matrix
    result_conv = result_conv(padsize/2:orig_size(1)-1+padsize/2,padsize/2:orig_size(2)-1+padsize/2,:);
end
end
%GPU computing performance test
%image1_cut_gpu=gpuArray(image1_cut);
%image2_cut_gpu=gpuArray(image2_cut);
%tic
%result_conv_gpu = fftshift(fftshift(real(ifft2(conj(fft2(image1_cut_gpu)).*fft2(image2_cut_gpu))), 1), 2);
%toc
%result_conv2=gather(result_conv_gpu);
%result_conv=result_conv2;
%for i=1:size(image1_cut,3)
%	result_conv(:,:,i) = fftshift(fftshift(real(ifft2(conj(fft2(image1_cut(:,:,i))).*fft2(image2_cut(:,:,i)))), 1), 2);
%end

%% Calculate correlation coeficients for a stack of image pairs
function corr_map = calculate_correlation_map(img1, img2)
validateattributes(img1, {'numeric'}, {'real','3d'}, mfilename, 'img1', 1);
validateattributes(img2, {'numeric'}, {'real','3d'}, mfilename, 'img2', 2);
N = size(img1, 3);
n = size(img1, 1) * size(img1, 2);
a = reshape(img1, [n N]);
b = reshape(img2, [n N]);
mean_a = sum(a) / n;
mean_b = sum(b) / n;
corr_map = zeros(N, 1);
for i=1:N
    % All this is a long, but fast way of calculating
    %   corr_map(i) = corr2(img1(:,:,i), img2(:,:,i))
    a_ = a(:,i) - mean_a(i);
    b_ = b(:,i) - mean_b(i);
    corr_map(i) = sum(a_.*b_) / sqrt(sum(a_.*a_) * sum(b_.*b_));
end
end

%% image deformation: grey values of the image at the positions X, Y. enlarged: from piv.enlarge_image (spline), or []
function out = deform_image(xs, ys, img, enlarged, X, Y, method)
if isempty(enlarged)
    out = interp2(xs, ys, img, X, Y, method);
else
    out = piv.sample_enlarged(enlarged, size(img), X - xs(1) + 1, Y - ys(1) + 1);
end
end
