function [u,v,w]=velocities_before_smoothing(resultslist,frame,interp_missing,with_w)
%VELOCITIES_BEFORE_SMOOTHING Validated (else raw) velocities of a frame, the input of the data smoothing.
%   [u,v,w]=plot.velocities_before_smoothing(resultslist,frame,interp_missing,with_w)
%   interp_missing  true: missing vectors are interpolated (plot.fill_missing)
%   with_w          true: also the out-of-plane component w (stereo-PIV), else w = []
%   u, v and w are [] if the frame is not analyzed. Never returns the already smoothed velocities.
u=[]; v=[]; w=[];
if numel(resultslist{1,frame})==0
	return
end
if size(resultslist,1)>6 && numel(resultslist{7,frame})>0
	u=resultslist{7,frame};
	v=resultslist{8,frame};
else
	u=resultslist{3,frame};
	v=resultslist{4,frame};
end
if with_w
	w=stereo.w_of_frame(frame,false,resultslist);
end
if interp_missing && ~isempty(u)
	[u,v,w]=plot.fill_missing(u,v,w);
end
end
