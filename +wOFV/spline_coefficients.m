function C = spline_coefficients(I)
%SPLINE_COEFFICIENTS Coefficients for wOFV.spline_values: the same cubic spline as interp2(..., 'spline').
%   C = wOFV.spline_coefficients(I)     I: n x n, C: (n+2) x (n+2)
n = size(I, 1);
% the spline goes through all pixels. The first two and the last two pieces are the same polynomial ("not-a-knot")
M = spdiags(repmat([1 4 1]/6, n, 1), 0:2, n, n+2);
border = sparse([1 1 1 1 1 2 2 2 2 2], [1:5, n-2:n+2], [1 -4 6 -4 1 1 -4 6 -4 1], 2, n+2);
M = [M; border];
C = M\[I; zeros(2, n)];
C = (M\[C'; zeros(2, n+2)])';
end
