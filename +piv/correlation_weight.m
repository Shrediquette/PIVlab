function weight = correlation_weight(ia, first_pass, mask_auto)
%CORRELATION_WEIGHT Weights for the correlation matrix (ia x ia, displacement 0 in the centre), before the peak search.
%   First pass:   with mask_auto = 1, the 3 x 3 points in the centre are weakened (no autocorrelation).
%   Later passes: the peak must be near the centre, because the displacement is already known roughly.
%   []: no weights needed.
%   Used by piv.fft_pass_gpu, piv.piv_FFTlsm and piv.piv_FFTensemble. piv.piv_FFTmulti has the same rules in its own code.
weight = [];
centre = floor(ia/2) + 1;
r = floor(ia/3);
if first_pass
    if mask_auto == 1
        g = fspecial('gaussian', 3, 1.5);
        weight = ones(ia);
        weight(centre + (-1:1), centre + (-1:1)) = 1 - g / g(2, 2);
    end
elseif r >= 3
    if mask_auto == 1, r = 4; end
    weight = zeros(ia);
    weight(centre + (-r:r), centre + (-r:r)) = fspecial('disk', r);
    weight = weight / max(weight(:));
end
end
