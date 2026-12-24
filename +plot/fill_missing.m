function [u,v,w]=fill_missing(u,v,w)
%FILL_MISSING Interpolate missing vectors before smoothing and derived parameters are calculated.
%   [u,v]=plot.fill_missing(u,v)
%   [u,v,w]=plot.fill_missing(u,v,w)   w: out-of-plane component (stereo-PIV), [] = none
% A vector is missing if u or v is NaN. The vector data itself (resultslist rows 3-9) is not changed.
% Shared by plot.derivative_calc, plot.temporal_smooth, plot.temporal_smooth_all and pivlab.derive.
if nargin<3
	w=[];
end
missing=isnan(u) | isnan(v);
if ~any(missing(:))
	return
end
u(missing)=NaN;
v(missing)=NaN;
u=misc.inpaint_nans(u,4);
v=misc.inpaint_nans(v,4);
if ~isempty(w)
	w(missing)=NaN;
	w=misc.inpaint_nans(w,4);
end
end
