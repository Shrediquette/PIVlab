function [u_out, v_out, typevector_out, w_out, C] = temporal_stats(U, V, TV, operation, W)
%TEMPORAL_STATS Temporal mean, sum or turbulence statistics of a vector field series (no GUI).
%   [u_out, v_out, typevector_out, w_out, C] = plot.temporal_stats(U, V, TV, operation, W)
%
%   U, V       H x W x N displacements of the selected frames
%   TV         H x W x N typevectors of the selected frames (3 = second peak is treated as valid)
%   operation  'mean', 'sum' or 'turbulence' (the mean, and C)
%   W          H x W x N out-of-plane component (stereo-PIV), [] or left out in 2D
%
%   typevector_out  0 where the vector is masked in all frames, 2 where more than 50 % of the
%                   vectors were interpolated, else 1. For the mean, vectors with less than 25 %
%                   valid measurements are set to NaN.
%   w_out           with the same rule as u; [] without W
%   C               'turbulence': covariances of the fluctuations (plot.turbulence_covariances), else []
%
%   Used by plot.temporal_operation (GUI), pivlab.temporal and pivlab.turbulence.
if nargin < 5
    W = [];
end
TV(TV == 3) = 1; % 2nd-peak valid counts as a good measurement
typevectormean=mean(TV,3);
typevector_out=ones(size(TV,1),size(TV,2));
typevector_out(typevectormean==0)=0; %masked in all frames
typevector_out(typevectormean>1.5)=2; %if more than 50% of vectors are interpolated, then mark vector in mean as interpolated too.
too_few=typevectormean>=1.75; %less than 25 % valid measurements
u_out=combine(U,operation,too_few);
v_out=combine(V,operation,too_few);
w_out=[];
if ~isempty(W)
    w_out=combine(W,operation,too_few);
end
C=[];
if strcmp(operation,'turbulence')
    C=plot.turbulence_covariances(U,V,too_few,W);
end
end

function out = combine(in, operation, too_few)
if strcmp(operation,'sum')
    out=sum(in,3,'omitnan');
else
    out=mean(in,3,'omitnan');
    out(too_few)=nan;
end
end
