function SuggestPIVsettings(~, ~, ~)
handles=gui.gethand;
selected=2*floor(get(handles.fileselector, 'value'))-1;
filepath=gui.retr('filepath');
ok=gui.checksettings;
pivlab_axis = gui.retr('pivlab_axis');
if ok==1
	gui.custom_msgbox('msg',getappdata(0,'hgui'),'Suggestion for PIV settings',{'Please select a rectangle';'that encloses the area that';'you want to analyze.'},'modal',{'OK'},'OK');
	regionOfInterest = images.roi.Rectangle(pivlab_axis);
	%regionOfInterest.EdgeAlpha=0.75;
	regionOfInterest.LabelVisible = 'on';
	regionOfInterest.Tag = 'suggestRect';
	regionOfInterest.Color = 'r';
	regionOfInterest.StripeColor = 'k';
	axes(gui.retr('pivlab_axis'))
	if get (handles.algorithm_selection,'Value')==4 %wOFV algorithm)
		regionOfInterest.InteractionsAllowed="translate";
		regionOfInterest.FixedAspectRatio=1;
		regionOfInterest.AspectRatio=1;
	end
	draw(regionOfInterest);
	roirect=round(regionOfInterest.Position);
	if get (handles.algorithm_selection,'Value')==4 %wOFV algorithm)
		%change selected region size to the next smaller power of two
		NearImSqSize = 2^(nextpow2(roirect(3))-1);
		if NearImSqSize < 64
			NearImSqSize=64;
		end
		deltasize=round(roirect(3) - NearImSqSize);
		regionOfInterest.Position = [roirect(1:2)+deltasize/2 NearImSqSize NearImSqSize];
		regionOfInterest.Label=['Adjusted size to ' num2str(NearImSqSize) ' x ' num2str(NearImSqSize) ' px'];
		roirect=round(regionOfInterest.Position);
	end

	if numel(roirect) == 4
		if roirect(3) < 64 || roirect(4)< 64
			gui.custom_msgbox('warn',getappdata(0,'hgui'),'Suggestion for PIV settings',{'The rectangle you selected is too small.';'Please select a larger rectangle.';'(should be larger than 64 x 64 pixels)'},'modal');
		else
			plot.overlay_text(gui.retr('pivlab_axis'),'hint','Please wait...','centre','large');
			drawnow
			[A,~] = import.get_img(selected);
			[B,~] = import.get_img(selected+1);
			A_raw = A;
			B_raw = B;
			A=A(roirect(2):roirect(2)+roirect(4)-1,roirect(1):roirect(1)+roirect(3)-1);
			B=B(roirect(2):roirect(2)+roirect(4)-1,roirect(1):roirect(1)+roirect(3)-1);
			clahe=1;
			highp=0;
			intenscap=0;
			clahesize=64;
			highpsize=15;
			wienerwurst=0;
			wienerwurstsize=3;
			do_correlation_matrices=0;

			stretcher = stretchlim(A);
			minintens = stretcher(1);
			maxintens = stretcher(2);

			A = preproc.PIVlab_preproc( ...
				in=A, roirect=[], clahe=clahe, clahesize=clahesize, highp=highp, ...
				highpsize=highpsize, intenscap=intenscap, wienerwurst=wienerwurst, ...
				wienerwurstsize=wienerwurstsize, minintens=minintens, maxintens=maxintens);

			stretcher = stretchlim(B);
			minintens = stretcher(1);
			maxintens = stretcher(2);

			B = preproc.PIVlab_preproc( ...
				in=B, roirect=[], clahe=clahe, clahesize=clahesize, highp=highp, ...
				highpsize=highpsize, intenscap=intenscap, wienerwurst=wienerwurst, ...
				wienerwurstsize=wienerwurstsize, minintens=minintens, maxintens=maxintens);

			interrogationarea=round(min(size(A))/4);
			if interrogationarea > 128
				interrogationarea = 128;
			end
			step=round(interrogationarea/4);
			if step < 6
				step=6;
			end
			[x, y, u, v, typevector,~,correlation_matrices] = piv.piv_FFTmulti( ...
				image1=A, image2=B, interrogationarea=interrogationarea, step=step, ...
				subpixfinder=1, mask_inpt=[], roi_inpt=[], passes=1, int2=32, int3=16, ...
				int4=16, imdeform='*linear', repeat=1, mask_auto=0, ...
				do_linear_correlation=0, do_correlation_matrices=do_correlation_matrices, ...
				repeat_last_pass=0, delta_diff_min=0);
			u=medfilt2(u);
			v=medfilt2(v);
			u=misc.inpaint_nans(u,4);
			v=misc.inpaint_nans(v,4);
			maxvel=max(max(sqrt(u.^2+v.^2)));
			%minimum size recommendation based on displacement
			recommended1=ceil(4*maxvel/2)*2;

			A_part=A;
			B_part=B;

			if strncmp (class(A),'uint8',6)
				A_part(A_part<=80)=0;
				A_part(A_part>80)=255;
				B_part(B_part<=80)=0;
				B_part(B_part>80)=255;
			elseif strncmp (class(A),'uint16',6)
				A_part(A_part<=80*255)=0;
				A_part(A_part>80*255)=255*255;
				B_part(B_part<=80*255)=0;
				B_part(B_part>80*255)=255*255;
			elseif strncmp (class(A),'double',6)
				A_part(A_part<=80/255)=0;
				A_part(A_part>80/255)=255/255;
				B_part(B_part<=80/255)=0;
				B_part(B_part>80/255)=255/255;
			end
			[~,numA]=bwlabeln(A_part,8);
			[~,numB]=bwlabeln(B_part,8);
			XA=((numA+numB)/2)/(size(A_part,1)*size(A_part,2));
			YA=8/XA;
			%minimum size recommendation based on particle density
			recommended2=round(sqrt(YA)/2)*2; % 8 peaks are in Z*Z area
			%minimum size recommendation based on experience with "normal PIV images"
			recommended3= 32; %relativ allgemeingÃ¼ltiger Erfahrungswert
			recommendation = median([recommended1 recommended2 recommended3]);
			if get (handles.algorithm_selection,'Value')==4 %wOFV algorithm)
				% use the PIV recommendation to perform another PIV analysis (with recommended settings and higher resolution) and use that to estimate wOFV settings...
				[x, y, u, v, ~,~,~] = piv.piv_FFTmulti( ...
					image1=A, image2=B, interrogationarea=double(recommendation)*2, ...
					step=double(recommendation), subpixfinder=1, mask_inpt=[], roi_inpt=[], ...
					passes=2, int2=double(recommendation), int3=16, int4=16, ...
					imdeform='*linear', repeat=0, mask_auto=0, do_linear_correlation=0, ...
					do_correlation_matrices=0, repeat_last_pass=0, delta_diff_min=0);
				[u,v] = postproc.PIVlab_postproc( ...
					u=u, v=v, valid_vel=[], do_stdev_check=1, stdthresh=6, ...
					do_local_median=1, neigh_thresh=3); %validate results
				u=misc.inpaint_nans(u,4); %fill holes
				v=misc.inpaint_nans(v,4);
				[EtaPred,PatchSizePred] = wOFV.PredictSmoothnessCoefficient(x,y,u,v,A,B);
				gui.toolsavailable(1)
                gui.custom_msgbox('msg',getappdata(0,'hgui'),'Suggestion for wOFV settings',{'These are the recommendations for wOFV parameters:';[''];['Smoothness (eta): ' num2str(EtaPred)];['Patch size: ' num2str(PatchSizePred)];[''];'The settings are updated automatically.'},'modal',{'OK'},'OK');
				set (handles.ofv_median,'Value', 1); %revert to default?
				set(handles.ofv_pyramid_levels,'Value', 3); %revert to default?
				set (handles.ofv_eta,'String', num2str(EtaPred)); %predicted value

				if gui.retr('parallel')==0
					set (handles.text_parallelpatches,'visible','off')
					set (handles.ofv_parallelpatches,'visible','off')
					set (handles.ofv_parallelpatches,'Value',1)
				else
					set (handles.text_parallelpatches,'visible','on')
					set (handles.ofv_parallelpatches,'visible','on')
					switch PatchSizePred
						case 128
							set (handles.ofv_parallelpatches,'Value',2);
						case 256
							set (handles.ofv_parallelpatches,'Value',3);
						case 512
							set (handles.ofv_parallelpatches,'Value',4);
						case 1024
							set (handles.ofv_parallelpatches,'Value',5);
						otherwise
							set (handles.ofv_parallelpatches,'Value',6);
					end
				end
				delete(findobj('tag','hint'));
			else
				%[recommended1 recommended2 recommended3]
				gui.custom_msgbox('msg',getappdata(0,'hgui'),'Suggestion for PIV settings',{'These are the recommendations for the size of the final interrogation area:';[''];['Based on the displacements: ' num2str(recommended1) ' pixels'];['Based on the particle count: ' num2str(recommended2) ' pixels'];['Based on practical experience: ' num2str(recommended3) ' pixels'];[''];'The settings are automatically updated with the median of the recommendation.'},'modal',{'OK'},'OK');
				if ~ismember(get(handles.algorithm_selection,'Value'), [5 6]) %least squares matching uses the same window sizes
					set(handles.algorithm_selection,'Value', 1)
				end
				set (handles.pass1_size, 'String', recommendation*2); %two times the minimum recommendation
				set (handles.pass1_step, 'String', recommendation);
				set(handles.pass2_enable,'Value',1); %pass2
				set(handles.pass2_size,'String',recommendation); %pass2 size
				set(handles.pass3_enable, 'Value',0); %pass3
				set(handles.pass3_size,'String',recommendation); %pass3 size
				set(handles.pass4_enable, 'Value',0); %pass4
				set(handles.pass4_size,'String',recommendation); %pass4 size
				%set(handles.popupmenu16,'Value',1);
				set(handles.subpixel_estimator,'value',1);
				%set(handles.Repeated_box,'value',0);
				set(handles.correlation_robustness,'value',1)
				set(handles.disable_autocorrelation,'value',0);
				piv.pass2_checkbox_Callback(handles.pass2_enable)
				piv.pass3_checkbox_Callback(handles.pass3_enable)
				piv.pass4_checkbox_Callback(handles.pass4_enable)
				piv.pass2_size_Callback(handles.pass2_size)
				piv.pass3_size_Callback(handles.pass3_size)
				piv.pass4_size_Callback(handles.pass4_size)
				piv.algorithm_selection_Callback(handles.algorithm_selection)
				piv.step_Callback(handles.pass1_step)
				piv.dispinterrog
				delete(findobj('tag','hint'));
			end
		end
	end
	delete(findobj('Tag','suggestRect'));
end
