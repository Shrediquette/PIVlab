function [f, g] = functional(theta, P)
%FUNCTIONAL What the optical flow minimises (equation 5 in Jassal et al. 2025), and its gradient.
%   [f, g] = wOFV.functional(theta, P)
%   theta   wavelet coefficients of the displacement in y and x direction (vector)
%   P       see wOFV.solve_patch
%   f       1/4 * sum(d^2/(2*alpha) - eta*log(alpha) + alpha) + smoothness term
%           d: difference of both images, after each was moved by half of the displacement
%           alpha: weight of every pixel, calculated from d (equation 13). Pixels with a large difference count less
%   The factor 1/4 of the image term was already in the original program. It is a part of the meaning of eta.
m = P.m;
T1 = reshape(theta(1:m*m), m, m);
T2 = reshape(theta(m*m+1:end), m, m);
V1 = P.half_inverse*(T1*P.inverseT);
V2 = P.half_inverse*(T2*P.inverseT);
n = P.n + 1;
A = interpolate(P.I0, mirror(P.X - V1, n), mirror(P.Y - V2, n), P.on_card);
B = interpolate(P.I1, mirror(P.X + V1, n), mirror(P.Y + V2, n), P.on_card);
d = (A - B).*P.mask;
S = A + B;

%% Image term
d2 = d.*d;
alpha = P.eta/2 + sqrt(P.eta^2/4 + d2/2);
value = 0.25*(d2./(2*alpha) - P.eta*log(alpha/P.eta) + alpha - P.eta);
q = -0.125*d./alpha.*P.mask;
G1 = P.Fw*((q.*(P.D*S))*P.FwT);
G2 = P.Fw*((q.*(S*P.DT))*P.FwT);

%% Smoothness term (viscosity)
[R1, R2] = wOFV.viscosity(T1, T2, P.N);
R = [R1(:); R2(:)];

f = sum(P.w'*value*P.w, 'double') + 0.5*sum(theta.*R, 'double');
g = [G1(:); G2(:)] + R;
end

function x = mirror(x, n)
% positions outside of the image are mirrored at the border
x = n - abs(n - 1 - abs(x - 1));
end

function I = interpolate(image, X, Y, on_card)
% grey values at the positions X (row), Y (column), cubic spline
if on_card
    I = wOFV.spline_values(image, X, Y);
else
    I = image(X, Y);
end
end
