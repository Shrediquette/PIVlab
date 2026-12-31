function ok = gpu_windows(s)
%GPU_WINDOWS Can the Rust version calculate at least one pass with these window sizes on the graphics card?
%   ok = piv_rust.gpu_windows(s)
%   s    settings struct of piv.analyze_pair
%   Windows smaller than 64 px run on the graphics card if their size is 2^a or 3 * 2^a (8, 16, 24, 32, 48), see
%   supports_fft in rust_piv/src/gpu.rs. The processor is faster with the others, e.g. 12, 20 or 40 px.
%   The least squares matching and the optical flow always run on the graphics card.
if ismember(s.algorithm, {'lsm', 'ofv'}) || s.do_pad == 1 % with zeros around the windows: always a suitable size
    ok = true;
    return
end
[~, ia] = piv_rust.possible(s.algorithm, s);
ok = any(ia >= 64 | ismember(ia, [8 16 24 32 48]));
end
