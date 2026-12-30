// Passes of the FFT algorithm (piv.rs). One interrogation window per workgroup: correlation, first and second peak.
// Added in front by gpu.rs: N, LOG, NN (size of the FFT, log2(N), N*N), W, WW (window size, W*W; W < N: linear correlation
// with zeros around the window), SHIFTS (5: product of the correlation matrices of 5 shifted windows, otherwise 1),
// PRODUCT (WW, or 1 if there is no product)
struct Pass {
    step: u32, ny: u32, nx: u32, ay: u32, ax: u32, ah: u32,
    by: u32, bx: u32, bh: u32, first: u32, last: u32, weighted: u32,
    gauss_2d: u32, u0: u32, u1: u32, u2: u32,
    starts: array<vec4<u32>, 5>, // of the shifted windows, in image 1 and 2
}
@group(0) @binding(0) var<uniform> p: Pass;
@group(0) @binding(1) var<storage, read> a: array<f32>;
@group(0) @binding(2) var<storage, read> b: array<f32>;
@group(0) @binding(3) var<storage, read> weight: array<f32>;
@group(0) @binding(4) var<storage, read> tw: array<vec2<f32>>;
@group(0) @binding(5) var<storage, read_write> result: array<vec4<f32>>; // peaks of all windows, then correlation coefficients

var<workgroup> z: array<vec2<f32>, NN>;
var<workgroup> part: array<vec4<f32>, 256>;
var<workgroup> product: array<f32, PRODUCT>;

fn mul(a: vec2<f32>, b: vec2<f32>) -> vec2<f32> {
    return vec2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x);
}
fn rev(i: u32) -> u32 { return reverseBits(i) >> (32u - LOG); }

fn place(y: u32, x: u32) -> u32 { return rev(y) + rev(x) * N; }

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

// correlation matrix of the shift that was calculated last, displacement 0 in the centre, largest possible value 1
fn one_plane(i: u32) -> f32 {
    return z[place((i % W + N - W / 2u) % N, (i / W + N - W / 2u) % N)].x / f32(4u * NN * WW);
}
fn plane(i: u32) -> f32 {
    if (SHIFTS > 1u) { return product[i]; }
    return one_plane(i);
}
var<private> rest: f32; // value outside of the search area
fn searched(i: u32) -> f32 {
    if (p.weighted == 1u) { return plane(i) * weight[i] + rest * (1.0 - weight[i]); }
    return plane(i);
}
// the second peak is searched without the limited search area
fn searched_second(i: u32) -> f32 {
    if (p.first == 1u) { return searched(i); }
    return plane(i);
}

const NONE: f32 = 1e30; // = no result, NaN in gpu.rs
struct Fit { x: f32, y: f32, sigma: f32 }

fn width(square: f32) -> f32 { return sqrt(max(square, 0.0)); }

// Gauss fit; f: values around the point i, y first (0..1)
fn fit(i: u32, f: array<f32, 9>) -> Fit {
    var v = f;
    let place = vec2(f32(i / W), f32(i % W)) - f32(W / 2u);
    if (p.gauss_2d == 1u) { // Nobach & Honkanen (2005), Experiments in Fluids 38: 511-515
        var c10 = 0.0; var c01 = 0.0; var c11 = 0.0; var c20 = 0.0; var c02 = 0.0;
        for (var k = 0u; k < 9u; k++) {
            if (!(v[k] > 0.0)) { return Fit(NONE, NONE, 0.0); }
            let l = log(v[k]);
            let a = f32(k / 3u) - 1.0; let b = f32(k % 3u) - 1.0; // x, y
            c10 += a * l / 6.0;
            c01 += b * l / 6.0;
            c11 += a * b * l / 4.0;
            c20 += (3.0 * a * a - 2.0) * l / 6.0;
            c02 += (3.0 * b * b - 2.0) * l / 6.0;
        }
        let d = 4.0 * c20 * c02 - c11 * c11;
        return Fit(place.x + (c11 * c01 - 2.0 * c10 * c02) / d, place.y + (c11 * c10 - 2.0 * c01 * c20) / d,
            max(width(-1.0 / (2.0 * c20)), width(-1.0 / (2.0 * c02))));
    }
    var r = Fit(NONE, NONE, 0.0);
    let centre = log(v[4]);
    if (v[3] > 0.0 && v[5] > 0.0) {
        let c = 2.0 * log(v[3]) - 4.0 * centre + 2.0 * log(v[5]);
        r.y = place.y + (log(v[3]) - log(v[5])) / c;
        r.sigma = width(-2.0 / c);
    }
    if (v[1] > 0.0 && v[7] > 0.0) {
        r.x = place.x + (log(v[1]) - log(v[7])) / (2.0 * log(v[1]) - 4.0 * centre + 2.0 * log(v[7]));
    }
    return r;
}
fn at_edge(i: u32) -> bool {
    let y = i % W; let x = i / W;
    return y == 0u || x == 0u || y == W - 1u || x == W - 1u;
}

@compute @workgroup_size(256)
fn main(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) li: u32) {
    let window = group.x + group.y * 1024u;
    let used = window < p.ny * p.nx;
    let oy = (window % p.ny) * p.step;
    let ox = (window / p.ny) * p.step;
    var ok = used;
    var coefficient = 0.0;
    var offset = 0.0; // value that the mean grey values would add to the correlation matrix
    for (var s = 0u; s < SHIFTS; s++) {
        let oa = p.ay + oy + (p.ax + ox) * p.ah + p.starts[s].x;
        let ob = p.by + oy + (p.bx + ox) * p.bh + p.starts[s].y;
        var high = vec4<f32>(-1e30);
        var sum = vec4<f32>(0.0);
        var changes = vec4<f32>(0.0); // grey values change in x (a, b), in y (a, b)
        for (var i = li; i < NN; i += 256u) {
            let y = i % N; let x = i / N;
            if (y >= W || x >= W) { z[place(y, x)] = vec2(0.0); continue; }
            let v = vec2(a[oa + y + x * p.ah], b[ob + y + x * p.bh]);
            z[place(y, x)] = v;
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
        ok = ok && high.w < 1e29 && all(changes > vec4(0.5)) && all(high.xy + high.zw > 1e-6 * max(abs(high.xy), abs(high.zw)));

        var products = vec4<f32>(0.0);
        for (var i = li; i < WW; i += 256u) {
            let k = place(i % W, i / W);
            let v = z[k] - mean;
            z[k] = v;
            products += vec4(v * v, v.x * v.y, 0.0);
        }
        products = all_sum(products, li);
        if (s == 0u) { coefficient = products.z / sqrt(products.x * products.y); }
        let scale = inverseSqrt(max(products.xy / f32(WW), vec2(1e-30)));
        if (N == W) { offset = mean.x * scale.x * mean.y * scale.y; }
        for (var i = li; i < NN; i += 256u) { z[i] *= scale; }
        workgroupBarrier();

        // FFT of both windows at once (real and imaginary part)
        for (var d = 0u; d < 2u; d++) {
            for (var s = 0u; s < LOG; s++) {
                for (var j = li; j < NN / 2u; j += 256u) {
                    let k = j % (N / 2u); let line = j / (N / 2u);
                    let half = 1u << s;
                    let lo = k & (half - 1u);
                    let e = ((k - lo) << 1u) | lo;
                    let i0 = select(e * N + line, e + line * N, d == 0u);
                    let i1 = select((e + half) * N + line, e + half + line * N, d == 0u);
                    let v = mul(z[i1], tw[lo << (LOG - 1u - s)]);
                    let u = z[i0];
                    z[i0] = u + v;
                    z[i1] = u - v;
                }
                workgroupBarrier();
            }
        }
        // conj(A) * B
        for (var i = li; i < NN; i += 256u) {
            let m = (N - i % N) % N + ((N - i / N) % N) * N;
            if (i <= m) {
                let v = z[i]; let w = vec2(z[m].x, -z[m].y);
                let f = v + w; let g = v - w;
                let r = mul(vec2(f.x, -f.y), g);
                z[i] = vec2(r.y, -r.x);
                z[m] = vec2(r.y, r.x);
            }
        }
        workgroupBarrier();
        for (var d = 0u; d < 2u; d++) {
            for (var q = 0u; q < LOG; q++) {
                let s = LOG - 1u - q;
                for (var j = li; j < NN / 2u; j += 256u) {
                    let k = j % (N / 2u); let line = j / (N / 2u);
                    let half = 1u << s;
                    let lo = k & (half - 1u);
                    let e = ((k - lo) << 1u) | lo;
                    let i0 = select(e * N + line, e + line * N, d == 0u);
                    let i1 = select((e + half) * N + line, e + half + line * N, d == 0u);
                    let u = z[i0]; let v = z[i1];
                    let t = tw[lo << (LOG - 1u - s)];
                    z[i0] = u + v;
                    z[i1] = mul(u - v, vec2(t.x, -t.y));
                }
                workgroupBarrier();
            }
        }
        if (SHIFTS > 1u) {
            for (var i = li; i < PRODUCT; i += 256u) {
                product[i] = select(product[i] * one_plane(i), one_plane(i), s == 0u);
            }
            workgroupBarrier();
        }
    }

    // first peak
    rest = -offset; // first pass: weights against the autocorrelation
    if (p.weighted == 1u && p.first == 0u) { // limited search area
        rest = 0.0;
        if (N > W || SHIFTS > 1u) { // otherwise, the mean value is 0
            var sum = 0.0;
            for (var i = li; i < WW; i += 256u) { sum += plane(i); }
            rest = all_sum(vec4(sum, 0.0, 0.0, 0.0), li).x / f32(WW);
        }
    }
    var best = vec4<f32>(-1e30, 0.0, 1e30, 0.0);
    for (var i = li; i < WW; i += 256u) {
        let v = searched(i);
        best = better(best, vec4(v, f32(i), v, 0.0));
    }
    best = all_peak(best, li);
    let i1 = u32(best.y);
    var f: array<f32, 9>;
    var one = Fit(NONE, NONE, 0.0);
    if (!at_edge(i1)) {
        for (var k = 0u; k < 9u; k++) { f[k] = (searched(i1 + k % 3u + (k / 3u) * W - W - 1u) - best.z) / (best.x - best.z); }
        one = fit(i1, f);
    }

    // second peak: remove the first one, search again (without the limited search area)
    var two = Fit(NONE, NONE, 0.0);
    if (p.last == 1u) {
        var sigma = one.sigma;
        if (!(sigma > 0.0 && sigma < 1e6)) { sigma = f32(W / 2u - 1u) / 3.0; }
        var range = vec4<f32>(-1e30, 0.0, 1e30, 0.0);
        for (var i = li; i < WW; i += 256u) {
            let v = searched_second(i);
            range = better(range, vec4(v, f32(i), v, 0.0));
        }
        range = all_peak(range, li);
        var second = vec4<f32>(0.0, 0.0, 0.0, 0.0);
        for (var i = li; i < WW; i += 256u) {
            if (p.first == 0u && at_edge(i)) { continue; }
            let d = vec2(f32(i / W) - f32(i1 / W), f32(i % W) - f32(i1 % W));
            let v = (searched_second(i) - range.z) * (1.0 - exp(-dot(d, d) / (2.0 * sigma * sigma)));
            second = better(second, vec4(v, f32(i), 0.0, 0.0));
        }
        second = all_peak(second, li);
        let i2 = u32(second.y);
        if (second.x > 0.0 && !at_edge(i2)) {
            for (var k = 0u; k < 9u; k++) { f[k] = (searched_second(i2 + k % 3u + (k / 3u) * W - W - 1u) - range.z) / (range.x - range.z); }
            two = fit(i2, f);
        }
    }
    if (li == 0u && used) {
        result[window] = select(vec4(NONE), vec4(one.x, one.y, two.x, two.y), ok);
        result[window + p.ny * p.nx] = vec4(coefficient, 0.0, 0.0, 0.0);
    }
}
