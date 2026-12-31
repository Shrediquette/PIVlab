function [R1, R2] = viscosity(T1, T2, N)
%VISCOSITY Smoothness term of the optical flow: gradient for every wavelet coefficient.
%   [R1, R2] = wOFV.viscosity(T1, T2, N)
%   T1, T2   wavelet coefficients of the displacement in y and x direction
%   N        cell, N{d+1} = derivative of order d, see wOFV.filter_matrices
%   The value of the smoothness term is sum(T1.*R1 + T2.*R2, 'all')/2.
%   It has the form of the viscosity term of the Navier-Stokes equations: Schmidt, B. E., Sutton, J. A. (2021),
%   "A physical interpretation of regularization for optical flow methods in fluids", Experiments in Fluids 62.
R1 = (16/9)*N{5}*(T1*N{1}') + (25/9)*N{3}*(T1*N{3}') + N{1}*(T1*N{5}') + (8/9)*N{2}*(T2*N{4}') + (6/9)*N{4}*(T2*N{2}');
R2 = (16/9)*N{1}*(T2*N{5}') + (25/9)*N{3}*(T2*N{3}') + N{5}*(T2*N{1}') + (8/9)*N{4}*(T1*N{2}') + (6/9)*N{2}*(T1*N{4}');
end
