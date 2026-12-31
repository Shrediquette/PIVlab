// Preparation of the windows for the FFT of fast_fft.rs. Image 1 is turned by 180 degrees inside of the window (a(-n)): FFT(a(-n) + i b)^2 = .. + 2 i conj(A) B,
// so the correlation is the imaginary part of the inverse FFT, and no frequency needs its mirrored one.
// fast_fft.rs puts these parts together: constants, this file, fft_peaks.wgsl (piv.rs) or ensemble.wgsl or lsm_peaks.wgsl, small windows: FFT, large windows: fast_large.wgsl.
// Constants: N, NN (size of the FFT, N*N), W, WW (window size, W*W; W < N: zeros around the window), FOLD (W < N, but the correlation is
// periodic), SHIFTS (5: product of the correlation matrices of 5 shifted windows, otherwise 1), PRODUCT (WW, or 1 if there is no product),
// G (windows per workgroup), T = 256 / G (threads per window), T1 = max(1, T / 16)
struct Pass {
    step: u32, ny: u32, nx: u32, ay: u32, ax: u32, ah: u32,
    by: u32, bx: u32, bh: u32, first: u32, last: u32, weighted: u32,
    gauss_2d: u32, reference: f32, u1: u32, u2: u32, // reference: see size
    starts: array<vec4<u32>, 5>, // of the shifted windows, in image 1 and 2
}
@group(0) @binding(0) var<uniform> p: Pass;
@group(0) @binding(1) var<storage, read> a: array<f32>;
@group(0) @binding(2) var<storage, read> b: array<f32>;
@group(0) @binding(3) var<storage, read> weight: array<f32>;
@group(0) @binding(5) var<storage, read_write> result: array<vec4<f32>>;
var<workgroup> part: array<vec4<f32>, 256>;
var<private> slot: u32; // number of the window in the workgroup or in the part
var<private> lane: u32; // first thread of the window
// results of load
var<private> ok: bool;
var<private> structured: bool; // more than one grey value in both windows (not shifted)
var<private> coefficient: f32;
var<private> offset: f32; // value that the mean grey values would add to the correlation matrix
var<private> size: f32; // standard deviations of image 1 x image 2 / reference (SHIFTS > 1: product of all shifts), only for the ensemble
var<private> mean: vec2<f32>;
var<private> scale: vec2<f32>;
var<private> oa: u32; // first pixel of the window
var<private> ob: u32;
fn find(window: u32, s: u32) {
    let oy = (window % p.ny) * p.step;
    let ox = (window / p.ny) * p.step;
    oa = p.ay + oy + (p.ax + ox) * p.ah + p.starts[s].x;
    ob = p.by + oy + (p.bx + ox) * p.bh + p.starts[s].y;
}
// input of the FFT: mean 0, standard deviation 1, image 1 turned
fn pixel(i: u32) -> vec2<f32> {
    let y = i % N; let x = i / N;
    let ty = (N - y) % N; let tx = (N - x) % N;
    var v = vec2(0.0);
    if (N == W || (ty < W && tx < W)) { v.x = (a[oa + ty + tx * p.ah] - mean.x) * scale.x; }
    if (N == W || (y < W && x < W)) { v.y = (b[ob + y + x * p.bh] - mean.y) * scale.y; }
    return v;
}

fn all_max(v: vec4<f32>, li: u32) -> vec4<f32> {
    part[lane + li] = v;
    workgroupBarrier();
    if (li < T1) { var r = v; for (var k = li + T1; k < T; k += T1) { r = max(r, part[lane + k]); } part[lane + li] = r; }
    workgroupBarrier();
    if (li == 0u) { var r = part[lane]; for (var k = 1u; k < T1; k++) { r = max(r, part[lane + k]); } part[lane] = r; }
    workgroupBarrier();
    let r = part[lane];
    workgroupBarrier();
    return r;
}
fn all_sum(v: vec4<f32>, li: u32) -> vec4<f32> {
    part[lane + li] = v;
    workgroupBarrier();
    if (li < T1) { var r = v; for (var k = li + T1; k < T; k += T1) { r += part[lane + k]; } part[lane + li] = r; }
    workgroupBarrier();
    if (li == 0u) { var r = part[lane]; for (var k = 1u; k < T1; k++) { r += part[lane + k]; } part[lane] = r; }
    workgroupBarrier();
    let r = part[lane];
    workgroupBarrier();
    return r;
}
// x: largest value, y: its index (the first one), z: smallest value
fn better(a: vec4<f32>, b: vec4<f32>) -> vec4<f32> {
    let take = b.x > a.x || (b.x == a.x && b.y < a.y);
    return vec4(select(a.xy, b.xy, take), min(a.z, b.z), 0.0);
}
fn all_peak(v: vec4<f32>, li: u32) -> vec4<f32> {
    part[lane + li] = v;
    workgroupBarrier();
    if (li < T1) { var r = v; for (var k = li + T1; k < T; k += T1) { r = better(r, part[lane + k]); } part[lane + li] = r; }
    workgroupBarrier();
    if (li == 0u) { var r = part[lane]; for (var k = 1u; k < T1; k++) { r = better(r, part[lane + k]); } part[lane] = r; }
    workgroupBarrier();
    let r = part[lane];
    workgroupBarrier();
    return r;
}
fn place(y: u32, x: u32) -> u32 { return y + x * N; }

// correlation matrix of the shift that was calculated last, displacement 0 in the centre, largest possible value 1
fn one_plane(i: u32) -> f32 {
    if (FOLD) { // what is moved out of the window on one side comes in on the other side
        let y = (i % W + N - W / 2u) % N; let x = (i / W + N - W / 2u) % N;
        let y2 = select(y + N - W, y + W, y >= N / 2u) % N; let x2 = select(x + N - W, x + W, x >= N / 2u) % N;
        return (value(place(y, x)).y + value(place(y2, x)).y + value(place(y, x2)).y + value(place(y2, x2)).y) / (2.0 * f32(NN) * f32(WW));
    }
    return value(place((i % W + N - W / 2u) % N, (i / W + N - W / 2u) % N)).y / (2.0 * f32(NN) * f32(WW));
}
fn plane(i: u32) -> f32 {
    if (SHIFTS > 1u) { return product_at(i); }
    return one_plane(i);
}
fn load(window: u32, s: u32, li: u32) {
    find(window, s);
    var high = vec4<f32>(-1e30);
    var sum = vec4<f32>(0.0);
    var changes = vec4<f32>(0.0);
    for (var i = li; i < WW; i += T) {
        let y = i % W; let x = i / W;
        let v = vec2(a[oa + y + x * p.ah], b[ob + y + x * p.bh]);
        high = max(high, vec4(v, -v));
        sum += vec4(v, 0.0, 0.0);
        let row = vec2(a[oa + y], b[ob + y]);
        let column = vec2(a[oa + x * p.ah], b[ob + x * p.bh]);
        changes = max(changes, vec4(select(vec2(0.0), vec2(1.0), v != row), select(vec2(0.0), vec2(1.0), v != column)));
    }
    high = all_max(high, li);
    changes = all_max(changes, li);
    mean = all_sum(sum, li).xy / f32(WW);
    // no vector: windows with only one grey value, or whose grey values change only in x or only in y,
    // or that are partly outside of the image (-1e30, see deform.wgsl)
    let grey_values = high.w < 1e29 && all(high.xy + high.zw > 1e-6 * max(abs(high.xy), abs(high.zw)));
    if (s == 0u) { structured = ok && grey_values; }
    ok = ok && grey_values && all(changes > vec4(0.5));

    var products = vec4<f32>(0.0);
    for (var i = li; i < WW; i += T) {
        let y = i % W; let x = i / W;
        let v = vec2(a[oa + y + x * p.ah], b[ob + y + x * p.bh]) - mean;
        products += vec4(v * v, v.x * v.y, 0.0);
    }
    products = all_sum(products, li);
    if (s == 0u) { coefficient = products.z / sqrt(products.x * products.y); }
    if (s == 0u) { size = 1.0; }
    size *= sqrt(products.x) * sqrt(products.y) / (f32(WW) * p.reference);
    scale = inverseSqrt(max(products.xy / f32(WW), vec2(1e-30)));
    offset = 0.0;
    if (N == W || FOLD) { offset = mean.x * scale.x * mean.y * scale.y; }
}
fn keep(s: u32, li: u32) {
    for (var i = li; i < WW; i += T) {
        if (s == 0u) { set_product(i, one_plane(i)); } else { set_product(i, product_at(i) * one_plane(i)); }
    }
}
