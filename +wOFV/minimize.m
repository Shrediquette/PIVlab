function x = minimize(x, P)
%MINIMIZE Find the wavelet coefficients x with the smallest value of wOFV.functional.
%   x = wOFV.minimize(x, P)
%   L-BFGS method: like minFunc (M. Schmidt, 2005) with 8 stored steps, step length with cubic interpolation. The last
%   steps tell how the gradient changes. This gives a much better direction than the gradient alone.
%   P.scaling: first guess of 1/curvature for every coefficient.
max_iterations = 100;
max_evaluations = 300;
memory = 8;
tolerance = 1e-5;
[f, g] = wOFV.functional(x, P);
evaluations = 1;
[f, largest] = gather(f, max(abs(g)));
if largest <= tolerance
    return
end
S = zeros(numel(x), 0, 'like', x); % steps
Z = S;                             % P.scaling .* change of the gradient
SY = []; YZ = [];                  % their scalar products
for iteration = 1:max_iterations
    %% Direction
    z = P.scaling.*g;
    if iteration == 1
        direction = -z;
        slope = gather(sum(g.*direction, 'double'));
    else
        change = g - g_old;
        zc = P.scaling.*change;
        [ys, yy] = gather(sum(change.*step, 'double'), sum(change.*zc, 'double'));
        if ys > 1e-10
            first = 1;
            if size(S, 2) == memory
                first = 2;
            end
            S = [S(:,first:end), step];
            Z = [Z(:,first:end), zc];
            SY = SY(first:end,first:end);
            YZ = YZ(first:end,first:end);
            [a, b] = gather(S'*change, Z'*change);
            k = numel(a);
            SY(1:k,k) = double(a); % only the upper triangle is used
            YZ(1:k,k) = double(b);
            YZ(k,1:k) = double(b)';
            gamma = ys/yy;
        end
        if isempty(S)
            direction = -z;
        else
            % all stored steps at once (Byrd, Nocedal, Schnabel 1994)
            [a, b] = gather(S'*g, Z'*g);
            a = double(a);
            b = double(b);
            R = triu(SY);
            c = R\a;
            p = R'\(diag(diag(SY))*c + gamma*(YZ*c) - gamma*b);
            direction = -(gamma*z + S*single(p) - Z*single(gamma*c));
        end
        slope = gather(sum(g.*direction, 'double'));
    end
    if slope > -tolerance
        return
    end

    %% Step length: shorter steps until the value is small enough
    g_old = g;
    f_old = f;
    longest = gather(max(abs(direction)));
    t = 1;
    x_new = x + direction;
    [f, g] = wOFV.functional(x_new, P);
    [f, largest, slope_new] = gather(f, max(abs(g)), sum(g.*direction, 'double'));
    evaluations = evaluations + 1;
    while f > f_old + 1e-4*t*slope || ~isfinite(f)
        if isfinite(f)
            shorter = cubic_minimum(t, f_old, slope, f, slope_new);
        else
            shorter = 0.5*t;
        end
        t = min(max(shorter, 1e-3*t), 0.6*t);
        if t*longest <= tolerance
            return % no better value in this direction
        end
        x_new = x + t*direction;
        [f, g] = wOFV.functional(x_new, P);
        [f, largest, slope_new] = gather(f, max(abs(g)), sum(g.*direction, 'double'));
        evaluations = evaluations + 1;
    end
    x = x_new;
    step = t*direction;
    if largest <= tolerance || t*longest <= tolerance || abs(f - f_old) < tolerance || evaluations >= max_evaluations
        return
    end
end
end

function t = cubic_minimum(t2, f1, g1, f2, g2)
% minimum of the cubic polynomial with the values f1, f2 and the slopes g1, g2 at 0 and t2
d = g1 + g2 - 3*(f2 - f1)/t2;
r = d^2 - g1*g2;
if r >= 0
    r = sqrt(r);
    t = min(max(t2 - t2*((g2 + r - d)/(g2 - g1 + 2*r)), 0), t2);
else
    t = t2/2;
end
end
