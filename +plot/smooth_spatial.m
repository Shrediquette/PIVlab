function [u,v,w]=smooth_spatial(u,v,S,interp_missing,w)
%SMOOTH_SPATIAL 2D spatial smoothing of one velocity field (u,v), optionally with w.
%   [u,v]=plot.smooth_spatial(u,v,S,interp_missing)
%   [u,v,w]=plot.smooth_spatial(u,v,S,interp_missing,w)   w: out-of-plane component (stereo-PIV),
%                                                          smoothed exactly like u and v ([] = none)
% Uses "smoothn" by Damien Garcia with smoothing parameter S. When "interpolate
% missing data" is off, the original NaN positions are restored after smoothing.
if nargin<5
	w=[];
end
u=smooth_component(u,S,interp_missing);
v=smooth_component(v,S,interp_missing);
if ~isempty(w)
	w=smooth_component(w,S,interp_missing);
end
end

function x=smooth_component(x,S,interp_missing)
missing=isnan(x);
x=misc.smoothn(x,S);
if interp_missing==0 %user does not want to interpolate missing data, but wants to smooth anyway
	x(missing)=NaN;
end
end
