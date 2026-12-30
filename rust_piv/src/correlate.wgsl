// One interrogation window per workgroup: correlation of the two windows, first and second peak.
// N, LOG, NN (window size, log2(N), N*N) are added in front by gpu.rs
struct Pass {
    step: u32, ny: u32, nx: u32, ay: u32, ax: u32, ah: u32,
    by: u32, bx: u32, bh: u32, first: u32, last: u32, limited: u32,
}
@group(0) @binding(0) var<uniform> p: Pass;
@group(0) @binding(1) var<storage, read> a: array<f32>;
@group(0) @binding(2) var<storage, read> b: array<f32>;
@group(0) @binding(3) var<storage, read> weight: array<f32>;
@group(0) @binding(4) var<storage, read> tw: array<vec2<f32>>;
@group(0) @binding(5) var<storage, read_write> result: array<f32>;

var<workgroup> z: array<vec2<f32>, NN>;
var<workgroup> part: array<vec4<f32>, 256>;

fn mul(a: vec2<f32>, b: vec2<f32>) -> vec2<f32> {
    return vec2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x);
}
fn rev(i: u32) -> u32 { return reverseBits(i) >> (32u - LOG); }

fn all_min(v: vec4<f32>, li: u32) -> vec4<f32> {
    part[li] = v;
    workgroupBarrier();
    for (var s = 128u; s > 0u; s >>= 1u) {
        if (li < s) { part[li] = min(part[li], part[li + s]); }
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

// correlation matrix, displacement 0 in the centre
fn plane(i: u32) -> f32 {
    let y = (i % N + N / 2u) % N;
    let x = (i / N + N / 2u) % N;
    return z[rev(y) + rev(x) * N].x;
}
fn searched(i: u32) -> f32 {
    // the mean of the correlation matrix is 0, because the mean grey values were subtracted
    if (p.limited == 1u) { return plane(i) * weight[i]; }
    return plane(i);
}

struct Fit { x: f32, y: f32, sigma: f32, ok: bool }
// Gauss fit through 3 points; f: values at the centre, above, below, left, right (0..1)
fn fit(i: u32, f: array<f32, 5>) -> Fit {
    let l0 = log(f[0]); let up = log(f[1]); let down = log(f[2]); let left = log(f[3]); let right = log(f[4]);
    let cy = 2.0 * up - 4.0 * l0 + 2.0 * down;
    let cx = 2.0 * left - 4.0 * l0 + 2.0 * right;
    let centre = f32(N / 2u);
    return Fit(f32(i / N) + (left - right) / cx - centre, f32(i % N) + (up - down) / cy - centre, sqrt(max(-2.0 / cy, 0.0)), true);
}
fn at_edge(i: u32) -> bool {
    let y = i % N; let x = i / N;
    return y == 0u || x == 0u || y == N - 1u || x == N - 1u;
}

const NONE: f32 = 1e30; // = no result, NaN in gpu.rs

@compute @workgroup_size(256)
fn main(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) li: u32) {
    let window = group.x + group.y * 1024u;
    let used = window < p.ny * p.nx;
    let oy = (window % p.ny) * p.step;
    let ox = (window / p.ny) * p.step;
    let oa = p.ay + oy + (p.ax + ox) * p.ah;
    let ob = p.by + oy + (p.bx + ox) * p.bh;

    var low = vec4<f32>(1e30);
    var sum = vec4<f32>(0.0);
    for (var i = li; i < NN; i += 256u) {
        let va = a[oa + i % N + (i / N) * p.ah];
        let vb = b[ob + i % N + (i / N) * p.bh];
        z[rev(i % N) + rev(i / N) * N] = vec2(va, vb);
        low = min(low, vec4(va, -va, vb, -vb));
        sum += vec4(va, vb, 0.0, 0.0);
    }
    low = all_min(low, li);
    let mean = all_sum(sum, li).xy / f32(NN);
    // windows with only one grey value or outside of the image (-1e30, see deform.wgsl): no vector
    let ha = -low.y; let hb = -low.w;
    let ok = used && low.z > -1e29 && ha - low.x > 1e-6 * max(abs(ha), abs(low.x)) && hb - low.z > 1e-6 * max(abs(hb), abs(low.z));

    var products = vec4<f32>(0.0);
    for (var i = li; i < NN; i += 256u) {
        let v = z[i] - mean;
        z[i] = v;
        products += vec4(v.x * v.y, v.x * v.x, v.y * v.y, 0.0);
    }
    products = all_sum(products, li);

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

    // first peak
    var best = vec4<f32>(-1e30, 0.0, 1e30, 0.0);
    for (var i = li; i < NN; i += 256u) {
        let v = searched(i);
        best = better(best, vec4(v, f32(i), v, 0.0));
    }
    best = all_peak(best, li);
    let i1 = u32(best.y);
    var one = Fit(NONE, NONE, 0.0, false);
    if (!at_edge(i1)) {
        let r = best.x - best.z;
        one = fit(i1, array<f32, 5>(1.0, (searched(i1 - 1u) - best.z) / r, (searched(i1 + 1u) - best.z) / r,
            (searched(i1 - N) - best.z) / r, (searched(i1 + N) - best.z) / r));
    }

    // second peak: remove the first one, search again (without the limited search area)
    var two = Fit(NONE, NONE, 0.0, false);
    if (p.last == 1u) {
        var sigma = one.sigma;
        if (!(sigma > 0.0 && sigma < 1e6)) { sigma = f32(N / 2u - 1u) / 3.0; }
        var range = vec4<f32>(-1e30, 0.0, 1e30, 0.0);
        for (var i = li; i < NN; i += 256u) {
            let v = plane(i);
            range = better(range, vec4(v, f32(i), v, 0.0));
        }
        range = all_peak(range, li);
        var second = vec4<f32>(0.0, 0.0, 0.0, 0.0);
        for (var i = li; i < NN; i += 256u) {
            if (p.first == 0u && at_edge(i)) { continue; }
            let d = vec2(f32(i / N) - f32(i1 / N), f32(i % N) - f32(i1 % N));
            let v = (plane(i) - range.z) * (1.0 - exp(-dot(d, d) / (2.0 * sigma * sigma)));
            second = better(second, vec4(v, f32(i), 0.0, 0.0));
        }
        second = all_peak(second, li);
        let i2 = u32(second.y);
        if (second.x > 0.0 && !at_edge(i2)) {
            let r = range.x - range.z;
            two = fit(i2, array<f32, 5>((plane(i2) - range.z) / r, (plane(i2 - 1u) - range.z) / r, (plane(i2 + 1u) - range.z) / r,
                (plane(i2 - N) - range.z) / r, (plane(i2 + N) - range.z) / r));
        }
    }
    if (li == 0u && used) {
        let o = window * 5u;
        result[o] = select(NONE, one.x, ok);
        result[o + 1u] = select(NONE, one.y, ok);
        result[o + 2u] = select(NONE, two.x, ok);
        result[o + 3u] = select(NONE, two.y, ok);
        result[o + 4u] = products.x / sqrt(products.y * products.z);
    }
}
