function velocity = solve_patch(image1, image2, valid, s)
%SOLVE_PATCH Optical flow of one square patch.
%   velocity = wOFV.solve_patch(image1, image2, valid, s)
%   image1, image2  n x n px (n = power of 2), grey values 0 ... 1
%   valid           1 = image, 0 = masked
%   s               settings, see wOFV.analyze
%   velocity        n x n x 2: displacement in y and x direction [px]
%   The calculation starts with small images (image pyramid) and with the coarsest wavelets. Each result is the first
%   guess for the next finer wavelets, and then for the next larger images.
I0 = pyramid(image1, s.levels);
I1 = pyramid(image2, s.levels);
mask = pyramid(valid, s.levels);
velocity = [];
coarsest = 0;
for level = s.levels:-1:1
    n = size(I0{level}, 1);
    finest = log2(n) - 1;
    F = wOFV.filter_matrices(n);
    on_card = s.use_gpu == 1 && n >= 256; % the processor is faster with small images
    P = image_part(I0{level}, I1{level}, mask{level}, s.eta, on_card);
    slope = mean_slope(I0{level}, I1{level});
    if isempty(velocity)
        first = zeros(n, n, 2);
    else
        first = 2*imresize(velocity, [n n], 'bilinear');
    end
    W = F.Fw(1:2^coarsest,:);
    T1 = W*first(:,:,1)*W';
    T2 = W*first(:,:,2)*W';
    for scale = coarsest:finest
        m = 2^scale;
        T1(m,m) = T1(m,m); % finer wavelets start with 0
        T2(m,m) = T2(m,m);
        P = wavelet_part(P, F, m, slope, s.eta);
        theta = wOFV.minimize(convert([T1(:); T2(:)], on_card), P);
        theta = double(gather(theta));
        T1 = reshape(theta(1:m*m), m, m);
        T2 = reshape(theta(m*m+1:end), m, m);
        T1(2*m,2*m) = 0;
        T2(2*m,2*m) = 0;
    end
    T1 = T1(1:m,1:m);
    T2 = T2(1:m,1:m);
    velocity = cat(3, F.FwInv*T1*F.FwInv'.*mask{level}, F.FwInv*T2*F.FwInv'.*mask{level});
    if s.median > 0
        velocity(:,:,1) = medfilt2(velocity(:,:,1), [s.median s.median], 'symmetric');
        velocity(:,:,2) = medfilt2(velocity(:,:,2), [s.median s.median], 'symmetric');
    end
    coarsest = finest;
end
end

function P = image_part(I0, I1, mask, eta, on_card)
% everything that is the same for all scales of a pyramid level
n = size(I0, 1);
P.n = n;
P.eta = eta;
P.on_card = on_card;
[X, Y] = ndgrid(1:n, 1:n);
P.X = convert(X, on_card);
P.Y = convert(Y, on_card);
P.mask = convert(mask, on_card);
w = ones(n, 1); % trapezoidal rule: the border counts half
w([1 n]) = 0.5;
P.w = convert(w, on_card);
D = full(spdiags(repmat([-0.5 0.5], n, 1), [-1 1], n, n)); % gradient
D(1,1:3) = [-1.5 2 -0.5];
D(n,n-2:n) = [0.5 -2 1.5];
P.D = convert(D, on_card);
P.DT = P.D';
% one more pixel at the end, for the interpolation
I0 = I0([1:n n], [1:n n]);
I1 = I1([1:n n], [1:n n]);
if on_card
    P.I0 = convert(wOFV.spline_coefficients(I0), true);
    P.I1 = convert(wOFV.spline_coefficients(I1), true);
else
    P.I0 = griddedInterpolant(single(I0), 'spline');
    P.I1 = griddedInterpolant(single(I1), 'spline');
end
end

function P = wavelet_part(P, F, m, slope, eta)
% everything that belongs to one scale: m x m wavelets for each velocity component
r = 1:m;
P.m = m;
P.Fw = convert(F.Fw(r,:), P.on_card);
P.FwT = P.Fw';
P.half_inverse = convert(F.FwInv(:,r)/2, P.on_card); % half of the displacement, because both images are moved
P.inverseT = convert(F.FwInv(:,r)', P.on_card);
P.N = cell(1, 5);
for d = 0:4
    P.N{d+1} = convert(F.N(r,r,d+1), P.on_card);
end
% Expected curvature of the function in the direction of every wavelet coefficient. This makes the first step of
% wOFV.minimize much better, and it does not change the minimum.
d0 = diag(F.N(r,r,1));
d2 = diag(F.N(r,r,3));
d4 = diag(F.N(r,r,5));
w = sum(F.FwInv(:,r).^2, 1)';
image_term = 0.25*slope/eta*(w*w');
h1 = image_term + 16/9*d4*d0' + 25/9*d2*d2' + d0*d4';
h2 = image_term + 16/9*d0*d4' + 25/9*d2*d2' + d4*d0';
P.scaling = convert(1./[h1(:); h2(:)], P.on_card);
end

function m = mean_slope(I0, I1)
% mean squared gradient of both images
[gx, gy] = gradient((I0 + I1)/2);
m = mean((gx.^2 + gy.^2)/2, 'all');
end

function out = pyramid(I, levels)
% out{1} = I, every further image has half the size
out = cell(1, levels);
out{1} = I;
kernel = [1 2 1; 2 4 2; 1 2 1]/16;
for k = 2:levels
    n = size(I, 1);
    q = 1.5:2:n; % in the middle between two pixels
    I = interp2(conv2(I, kernel, 'same'), q, q', 'spline');
    out{k} = I;
end
end

function y = convert(x, on_card)
y = single(x);
if on_card
    y = gpuArray(y);
end
end
