function V = spline_values(C, X, Y)
%SPLINE_VALUES Cubic spline interpolation on the graphics card.
%   V = wOFV.spline_values(C, X, Y)
%   C      see wOFV.spline_coefficients (gpuArray, single)
%   X, Y   positions: row and column (gpuArray, single)
last = size(C, 1) - 3; % last piece of the spline
V = arrayfun(@value, X, Y);

    function v = value(x, y) % runs for every pixel at the same time
        i = min(max(floor(x), 1), last);
        j = min(max(floor(y), 1), last);
        t = x - i;
        r = 1 - t;
        a1 = r*r*r/6;
        a4 = t*t*t/6;
        a2 = 2/3 - t*t*(2 - t)/2;
        a3 = 1 - a1 - a2 - a4;
        t = y - j;
        r = 1 - t;
        b1 = r*r*r/6;
        b4 = t*t*t/6;
        b2 = 2/3 - t*t*(2 - t)/2;
        b3 = 1 - b1 - b2 - b4;
        v = b1*(a1*C(i,j) + a2*C(i+1,j) + a3*C(i+2,j) + a4*C(i+3,j)) ...
            + b2*(a1*C(i,j+1) + a2*C(i+1,j+1) + a3*C(i+2,j+1) + a4*C(i+3,j+1)) ...
            + b3*(a1*C(i,j+2) + a2*C(i+1,j+2) + a3*C(i+2,j+2) + a4*C(i+3,j+2)) ...
            + b4*(a1*C(i,j+3) + a2*C(i+1,j+3) + a3*C(i+2,j+3) + a4*C(i+3,j+3));
    end
end
