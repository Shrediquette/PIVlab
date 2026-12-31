// Used by the FFT passes of both algorithms (fft.wgsl, lsm_fft.wgsl): sums and maxima of all 256 threads of a workgroup.
// gpu.rs puts these parts together: constants, windows.wgsl, small_windows.wgsl or large_windows.wgsl, fft.wgsl + fft_peaks.wgsl or ensemble.wgsl, or lsm_fft.wgsl.
// Constants: N, LOG, NN (size of the FFT, log2(N), N*N), W, WW (window size, W*W; W < N: linear correlation with zeros
// around the window), SHIFTS (5: product of the correlation matrices of 5 shifted windows, otherwise 1), PRODUCT (WW, or 1
// if there is no product)
var<workgroup> part: array<vec4<f32>, 256>;

fn mul(a: vec2<f32>, b: vec2<f32>) -> vec2<f32> {
    return vec2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x);
}
fn all_max(v: vec4<f32>, li: u32) -> vec4<f32> {
    part[li] = v;
    workgroupBarrier();
    for (var s = 128u; s > 0u; s >>= 1u) {
        if (li < s) { part[li] = max(part[li], part[li + s]); }
        workgroupBarrier();
    }
    let r = part[0];
    workgroupBarrier();
    return r;
}
fn all_sum(v: vec4<f32>, li: u32) -> vec4<f32> {
    part[li] = v;
    workgroupBarrier();
    for (var s = 128u; s > 0u; s >>= 1u) {
        if (li < s) { part[li] += part[li + s]; }
        workgroupBarrier();
    }
    let r = part[0];
    workgroupBarrier();
    return r;
}
// x: largest value, y: its index (the first one), z: smallest value
fn better(a: vec4<f32>, b: vec4<f32>) -> vec4<f32> {
    let take = b.x > a.x || (b.x == a.x && b.y < a.y);
    return vec4(select(a.xy, b.xy, take), min(a.z, b.z), 0.0);
}
fn all_peak(v: vec4<f32>, li: u32) -> vec4<f32> {
    part[li] = v;
    workgroupBarrier();
    for (var s = 128u; s > 0u; s >>= 1u) {
        if (li < s) { part[li] = better(part[li], part[li + s]); }
        workgroupBarrier();
    }
    let r = part[0];
    workgroupBarrier();
    return r;
}
// conj(A) * B
fn multiply(li: u32) {
    for (var i = li; i < NN; i += 256u) {
        let m = (N - i % N) % N + ((N - i / N) % N) * N;
        if (i <= m) {
            let v = value(i); let w = value(m) * vec2(1.0, -1.0);
            let f = v + w; let g = v - w;
            let r = mul(vec2(f.x, -f.y), g);
            set_value(i, vec2(r.y, -r.x));
            set_value(m, vec2(r.y, r.x));
        }
    }
}
