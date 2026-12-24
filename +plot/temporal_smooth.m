function [u,v,w]=temporal_smooth(resultslist,frame,u,v,w)
%TEMPORAL_SMOOTH Temporal moving average of one frame over neighbouring frames.
%   [u,v]=plot.temporal_smooth(resultslist,frame,u,v)
%   [u,v,w]=plot.temporal_smooth(resultslist,frame,u,v,w)   w: out-of-plane component (stereo-PIV),
%       averaged exactly like u and v
% Returns the temporally-averaged velocity (u,v) for `frame`, averaging over the
% frames (2nd dimension of resultslist = time) within a centred window. The window
% neighbours are read/computed in local memory only — their stored results are NOT
% modified. The caller (plot.derivative_calc) passes in the already spatially-processed
% (u,v) for the current frame and stores the returned fields into resultslist{10/11,frame}.
%
% The "Temporal window" value is the number of neighbouring frames used on EACH side
% (half-width h). The frames are combined with a TRIANGULAR (Bartlett) weighting centred on
% the current frame, so the current frame counts most and the influence of a neighbour falls
% off linearly with its distance in time. For h=1 the weights are [0.25 0.5 0.25]. Values
% between the integers are possible, 0 = no temporal smoothing (see plot.temporal_weights).
%
% The calculation is the same as for all frames (plot.temporal_smooth_all) and on the command
% line (pivlab.derive): plot.velocities_before_smoothing, plot.temporal_window_average.

if nargin<5
	w=[];
end
has_w=~isempty(w);
handles=gui.gethand;
smooth_mode=get(handles.smooth_mode,'Value'); % 3 = time, 4 = 2D + time
do_2d=(smooth_mode==4); %neighbours get the 2D smoothing too in "2D + time" mode

%temporal window = number of neighbouring frames on each side (half-width)
h=str2double(get(handles.temporal_window,'String'));
if ~isfinite(h) || h<0
	h=2; set(handles.temporal_window,'String','2');
end
if h==0
	return %no neighbours --> nothing to average, return (u,v) unchanged
end

S=str2double(get(handles.smooth_param,'String'));
if isnan(S) || S<=0
	S=0.2;
end
interp_missing=get(handles.interpol_missing,'value');
ismean=gui.retr('ismean');
nframes=size(resultslist,2);

%the frames of the window: the current one as passed in, the neighbours prepared in the same way
U=cell(1,nframes);
V=cell(1,nframes);
W=cell(1,nframes);
U{frame}=u;
V{frame}=v;
W{frame}=w;
for f=max(1,frame-ceil(h)):min(nframes,frame+ceil(h))
	if f==frame || (numel(ismean)>=f && ismean(f)==1)
		continue %frames with temporal statistics must not contribute
	end
	[U{f},V{f},W{f}]=plot.velocities_before_smoothing(resultslist,f,interp_missing,has_w); %never the possibly-stale {10/11}
	if do_2d && ~isempty(U{f})
		[U{f},V{f},W{f}]=plot.smooth_spatial(U{f},V{f},S,interp_missing,W{f});
	end
end
u=plot.temporal_window_average(U,frame,h,interp_missing);
v=plot.temporal_window_average(V,frame,h,interp_missing);
if has_w
	w=plot.temporal_window_average(W,frame,h,interp_missing);
end
end
