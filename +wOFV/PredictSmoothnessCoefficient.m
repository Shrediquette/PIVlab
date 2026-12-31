function [EtaPred, PatchSizePred] = PredictSmoothnessCoefficient(x, y, u, v, I0, I1)
%PREDICTSMOOTHNESSCOEFFICIENT Suggest the smoothness and the patch size of the optical flow.
%   [EtaPred, PatchSizePred] = wOFV.PredictSmoothnessCoefficient(x, y, u, v, I0, I1)
%   x, y, u, v      result of a correlation analysis
%   I0, I1          image pair
%   EtaPred         smoothness setting (0 ... 100)
%   PatchSizePred   patch size [px]
%   See section "Automatic parameter adjustment" of Jassal et al. (2025), Journal of Open Research Software 13.

%% The largest square with a size of 2^k px
n = 2^floor(log2(min(size(I0))));
I0 = im2double(I0(1:n,1:n));
I1 = im2double(I1(1:n,1:n));
[X, Y] = ndgrid(1:n, 1:n);
interpolant = griddedInterpolant(x', y', v, 'linear', 'linear');
V1 = double(interpolant(X, Y));
interpolant = griddedInterpolant(x', y', u, 'linear', 'linear');
V2 = double(interpolant(X, Y));

%% Smoothness term of the correlation result
F = wOFV.filter_matrices(n);
N = cell(1, 5);
for d = 0:4
    N{d+1} = F.N(:,:,d+1);
end
T1 = F.Fw*V1*F.Fw';
T2 = F.Fw*V2*F.Fw';
[R1, R2] = wOFV.viscosity(T1, T2, N);
JR = sum(T1.*R1 + T2.*R2, 'all')/2;

%% Image term: difference of both images after they were moved with the correlation result
A = moved(I0, X - V1/2, Y - V2/2);
B = moved(I1, X + V1/2, Y + V2/2);
sigma = 2;
JD = trapz(trapz(log(1 + 0.5*(A - B).^2/sigma^2)));

%% Prediction
spacing = log2(x(1,2) - x(1,1));
EtaPred = floor(log10(abs(JD))) - floor(log10(abs(JR))) - spacing;
EtaPred = round(10*(EtaPred + 5)); % setting 0 ... 100
magnitude = sqrt(u.^2 + v.^2);
if round(mode(magnitude, 'all')) > 14
    PatchSizePred = 512;
else
    PatchSizePred = 256;
end
PatchSizePred = min(n, PatchSizePred); % not larger than the image
end

function I = moved(I, X, Y)
% grey values at the positions X, Y. The image is mirrored at its borders
n = size(I, 1) + 1;
I = griddedInterpolant(I([1:n-1 n-1], [1:n-1 n-1]), 'spline');
I = I(n - abs(n - 1 - abs(X - 1)), n - abs(n - 1 - abs(Y - 1)));
end
