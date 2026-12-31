function w = nuttall(M)
%NUTTALL Weight of the pixels of a patch in one direction (M x 1): 1 in the centre, about 0 in the outer 17 px.
%   The outer pixels are less accurate, because there, the image information outside of the patch is missing.
t = 2*pi*(0:M-33)'/(M-33);
w = 0.355768 - 0.487396*cos(t) + 0.144232*cos(2*t) - 0.012604*cos(3*t);
w = [zeros(16,1) + w(1); w; zeros(16,1) + w(end)];
end
