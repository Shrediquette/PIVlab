function F = filter_matrices(n)
%FILTER_MATRICES Wavelet transform (bior6.8) of a signal with n values (n = power of 2), written as matrices.
%   F = wOFV.filter_matrices(n)
%   F.Fw      n/2 x n: signal -> wavelet coefficients. The finest scale is left out, it is not used by the optical flow
%   F.FwInv   n x n/2: wavelet coefficients -> signal
%   F.N       n/2 x n/2 x 5: F.N(:,:,d+1) is the derivative of order d of a signal that is given by its coefficients
%   The matrices are calculated from the filter coefficients of the wavelet. They stay in the memory for the next call.
persistent stored
if isempty(stored)
    stored = cell(1, 12);
end
k = log2(n);
if isempty(stored{k})
    stored{k} = calculate(n);
end
F = stored{k};
end

function F = calculate(n)
% first half of the symmetric low-pass filters
decomposition = [0.00190883173648 -0.00191428612909 -0.01699063986760 0.01193456527973 0.04973290349094 ...
    -0.07726317316720 -0.09405920349574 0.42079628460983 0.82592299745840];
reconstruction = [0.01442628250562 0.01446750489680 -0.07872200106263 -0.04036797903034 0.41784910915027 0.75890772945365];
decomposition = [decomposition fliplr(decomposition(1:end-1))];
reconstruction = [reconstruction fliplr(reconstruction(1:end-1))];
high_decomposition = -reconstruction.*(-1).^(0:10);
high_reconstruction = decomposition.*(-1).^(0:16);
half = 1:n/2;
Fw = transform(n, decomposition, high_decomposition);
FR = transform(n, reconstruction, high_reconstruction);
FwInv = inv(full(Fw));
F.Fw = full(Fw(half,:));
F.FwInv = FwInv(:,half);
F.N = zeros(n/2, n/2, 5);
for d = 0:4
    F.N(:,:,d+1) = FR(half,:)*(filter_matrix(derivative_filter(reconstruction, d), n)*F.FwInv);
end
end

function W = transform(n, low, high)
% all levels of the wavelet transform. Each level separates the coarse half of the signal from the fine half
W = speye(n);
m = n;
while m > 1
    L = filter_matrix(low, m);
    H = filter_matrix(high, m);
    W = blkdiag([L(1:2:end,:); H(2:2:end,:)], speye(n-m))*W;
    m = m/2;
end
end

function A = filter_matrix(f, n)
% A*signal = signal, filtered with the symmetric filter f. The signal is mirrored at its borders. (Signals that are shorter
% than half of the filter: like in the matrices that were published with the original program)
h = (numel(f) - 1)/2;
row = zeros(numel(f), n);
col = row;
for k = -h:h
    position = (1:n) - k;
    q = mod(position - 1, n) + 1;
    left = position < 1;
    right = position > n;
    q(left) = n + 2 - q(left);
    q(left & q == n+1) = n - 1;
    q(right) = n - q(right);
    q(right & q == 0) = 2;
    row(k+h+1,:) = 1:n;
    col(k+h+1,:) = q;
end
A = sparse(row(:), col(:), repmat(f(:), n, 1), n, n);
end

function J = derivative_filter(f, d)
% filter that gives the derivative of order d of a signal, for the scaling function of the filter f
% (connection coefficients, eigenvector of a matrix with the autocorrelation of f)
n = numel(f);
c = conv(f, fliplr(f));
H = zeros(2*n-1);
for m = 1:2*n-1
    for k = 1:2*n-1
        lag = (m - n) - 2*(k - n);
        if abs(lag) < n
            H(k,m) = c(lag+n);
        end
    end
end
[V, E] = eig(H);
[~, i] = min(abs(diag(E) - 2^-d));
J = real(V(:,i));
if mod(d, 2) == 1
    J(n) = 0;
end
t = (1:2*n-1)' - n;
J = J/sum(t.^d.*J)*factorial(d)*(-1)^d;
end
