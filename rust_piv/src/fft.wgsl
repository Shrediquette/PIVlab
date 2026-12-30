// Correlation of a window for the FFT algorithm (piv.rs, then fft_peaks.wgsl) and the ensemble correlation (ensemble.rs, then
// ensemble.wgsl). See windows.wgsl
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
@group(0) @binding(5) var<storage, read_write> result: array<vec4<f32>>; // peaks of all windows, then correlation coefficients

// results of load
var<private> ok: bool;
var<private> structured: bool; // more than one grey value in both windows (not shifted)
var<private> coefficient: f32;
var<private> offset: f32; // value that the mean grey values would add to the correlation matrix
var<private> size: f32; // standard deviations of image 1 x image 2 / reference (SHIFTS > 1: product of all shifts), only for the ensemble

// correlation matrix of the shift that was calculated last, displacement 0 in the centre, largest possible value 1
fn one_plane(i: u32) -> f32 {
    return value(place((i % W + N - W / 2u) % N, (i / W + N - W / 2u) % N)).x / (4.0 * f32(NN) * f32(WW));
}
fn plane(i: u32) -> f32 {
    if (SHIFTS > 1u) { return product_at(i); }
    return one_plane(i);
}
// Read a window, bring it to mean 0 and standard deviation 1
fn load(window: u32, s: u32, li: u32) {
    let oy = (window % p.ny) * p.step;
    let ox = (window / p.ny) * p.step;
    let oa = p.ay + oy + (p.ax + ox) * p.ah + p.starts[s].x;
    let ob = p.by + oy + (p.bx + ox) * p.bh + p.starts[s].y;
    var high = vec4<f32>(-1e30);
    var sum = vec4<f32>(0.0);
    var changes = vec4<f32>(0.0); // grey values change in x (a, b), in y (a, b)
    for (var i = li; i < NN; i += 256u) {
        let y = i % N; let x = i / N;
        if (y >= W || x >= W) { set_value(place(y, x), vec2(0.0)); continue; }
        let v = vec2(a[oa + y + x * p.ah], b[ob + y + x * p.bh]);
        set_value(place(y, x), v);
        high = max(high, vec4(v, -v));
        sum += vec4(v, 0.0, 0.0);
        let row = vec2(a[oa + y], b[ob + y]);
        let column = vec2(a[oa + x * p.ah], b[ob + x * p.bh]);
        changes = max(changes, vec4(select(vec2(0.0), vec2(1.0), v != row), select(vec2(0.0), vec2(1.0), v != column)));
    }
    high = all_max(high, li);
    changes = all_max(changes, li);
    let mean = all_sum(sum, li).xy / f32(WW);
    // no vector: windows with only one grey value, or whose grey values change only in x or only in y,
    // or that are partly outside of the image (-1e30, see deform.wgsl)
    let grey_values = high.w < 1e29 && all(high.xy + high.zw > 1e-6 * max(abs(high.xy), abs(high.zw)));
    if (s == 0u) { structured = ok && grey_values; }
    ok = ok && grey_values && all(changes > vec4(0.5));

    var products = vec4<f32>(0.0);
    for (var i = li; i < NN; i += 256u) {
        let y = i % N; let x = i / N;
        if (y >= W || x >= W) { continue; }
        let k = place(y, x);
        let v = value(k) - mean;
        set_value(k, v);
        products += vec4(v * v, v.x * v.y, 0.0);
    }
    products = all_sum(products, li);
    if (s == 0u) { coefficient = products.z / sqrt(products.x * products.y); }
    if (s == 0u) { size = 1.0; }
    size *= sqrt(products.x) * sqrt(products.y) / (f32(WW) * p.reference);
    let scale = inverseSqrt(max(products.xy / f32(WW), vec2(1e-30)));
    offset = 0.0;
    if (N == W) { offset = mean.x * scale.x * mean.y * scale.y; }
    for (var i = li; i < NN; i += 256u) {
        let k = place(i % N, i / N);
        set_value(k, value(k) * scale);
    }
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
// SHIFTS > 1: multiply the correlation matrices of all shifted windows
fn keep(s: u32, li: u32) {
    for (var i = li; i < WW; i += 256u) {
        if (s == 0u) { set_product(i, one_plane(i)); } else { set_product(i, product_at(i) * one_plane(i)); }
    }
}
