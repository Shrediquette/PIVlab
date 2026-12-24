function xbar=temporal_window_average(fields,f,h,interp_missing)
%TEMPORAL_WINDOW_AVERAGE Triangular (Bartlett) weighted average of one velocity component over time.
%   xbar=plot.temporal_window_average(fields,f,h,interp_missing)
%   fields          1 x N cell array, the field of every frame ([] = frame does not take part)
%   f               frame; the average is formed over the frames f-h ... f+h
%   h               temporal window (plot.temporal_weights)
%   interp_missing  false: the NaN positions of frame f are restored
% NaN-aware: end frames and missing points use the weights of the available frames.
% Shared by plot.temporal_smooth (one frame) and plot.temporal_smooth_core (all frames).
nframes=numel(fields);
refsize=size(fields{f});
num=zeros(refsize); den=zeros(refsize);
[offs,wts]=plot.temporal_weights(h);
for k=1:numel(offs)
	g=f+offs(k);
	if g<1 || g>nframes || isempty(fields{g}) || ~isequal(size(fields{g}),refsize)
		continue %outside the dataset, missing, or a different grid size
	end
	wt=wts(k); %triangular weight, centred on the current frame
	xg=fields{g}; valid=~isnan(xg); xg(~valid)=0;
	num=num+wt*xg; den=den+wt*valid;
end
xbar=num./den; %0/0 -> NaN where no finite frame in the window
if interp_missing==0
	xbar(isnan(fields{f}))=NaN; %restore this frame's original NaNs (matches 2D smoothing)
end
end
