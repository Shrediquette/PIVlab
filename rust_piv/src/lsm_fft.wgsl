// FFT passes of the least squares matching (lsm.rs). One interrogation window per workgroup: correlation, first and second peak.
// N, LOG, NN (window size, log2(N), N*N) are added in front by gpu_lsm.rs
struct Pass {
    step: u32, ny: u32, nx: u32, ay: u32, ax: u32, ah: u32,
    by: u32, bx: u32, bh: u32, first: u32, last: u32, weighted: u32,
}
@group(0) @binding(0) var<uniform> p: Pass;
@group(0) @binding(1) var<storage, read> a: array<f32>;
@group(0) @binding(2) var<storage, read> b: array<f32>;
@group(0) @binding(3) var<storage, read> weight: array<f32>;
@group(0) @binding(4) var<storage, read> tw: array<vec2<f32>>;
@group(0) @binding(5) var<storage, read_write> result: array<vec4<f32>>;

var<workgroup> z: array<vec2<f32>, NN>;
var<workgroup> part: array<vec4<f32>, 256>;

fn mul(a: vec2<f32>, b: vec2<f32>) -> vec2<f32> {
    return vec2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x);
}
fn rev(i: u32) -> u32 { return reverseBits(i) >> (32u - LOG); }
fn place(i: u32) -> u32 { return rev(i % N) + rev(i / N) * N; }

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

// correlation matrix, displacement 0 in the centre
fn plane(i: u32) -> f32 {
    let y = (i % N + N / 2u) % N;
    let x = (i / N + N / 2u) % N;
    return z[rev(y) + rev(x) * N].x;
}

const NONE: f32 = 1e30; // = no result, NaN in gpu_lsm.rs
struct Fit { x: f32, y: f32, width: f32 }

// 3-point Gauss fit; f: values at the centre, above, below, left, right
fn fit(i: u32, f: array<f32, 5>) -> Fit {
    var r = Fit(NONE, NONE, 0.0);
    let largest = f32(N * N) / 36.0;
    r.width = largest;
    if (!(f[0] > 0.0)) { return r; }
    let l0 = log(f[0]);
    let vertical = f[1] > 0.0 && f[2] > 0.0;
    let horizontal = f[3] > 0.0 && f[4] > 0.0;
    var cy = 0.0;
    if (vertical) {
        cy = 2.0 * log(f[1]) - 4.0 * l0 + 2.0 * log(f[2]);
        if (cy < 0.0 && -2.0 / cy < largest) { r.width = -2.0 / cy; }
    }
    if (vertical && horizontal) {
        let left = log(f[3]); let right = log(f[4]);
        let cx = 2.0 * left - 4.0 * l0 + 2.0 * right;
        if (cx != 0.0 && cy != 0.0) {
            let centre = f32(N / 2u);
            let d = vec2(f32(i / N) - centre + (left - right) / cx, f32(i % N) - centre + (log(f[1]) - log(f[2])) / cy);
            if (all(abs(d) < vec2(centre - 1.0))) { r.x = d.x; r.y = d.y; }
        }
    }
    return r;
}
fn neighbours(i: u32) -> array<u32, 5> { // the correlation matrix is periodic
    let y = i % N; let x = i / N;
    return array<u32, 5>(i, (y + N - 1u) % N + x * N, (y + 1u) % N + x * N, y + (x + N - 1u) % N * N, y + (x + 1u) % N * N);
}

@compute @workgroup_size(256)
fn main(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) li: u32) {
    let window = group.x + group.y * 1024u;
    let used = window < p.ny * p.nx;
    let oy = (window % p.ny) * p.step;
    let ox = (window / p.ny) * p.step;
    let oa = p.ay + oy + (p.ax + ox) * p.ah;
    let ob = p.by + oy + (p.bx + ox) * p.bh;

    var high = vec4<f32>(-1e30);
    var sum = vec4<f32>(0.0);
    var changes = vec4<f32>(0.0); // grey values change in x (a, b), in y (a, b)
    for (var i = li; i < NN; i += 256u) {
        let y = i % N; let x = i / N;
        let v = vec2(a[oa + y + x * p.ah], b[ob + y + x * p.bh]);
        z[place(i)] = v;
        high = max(high, vec4(v, -v));
        sum += vec4(v, 0.0, 0.0);
        let row = vec2(a[oa + y], b[ob + y]);
        let column = vec2(a[oa + x * p.ah], b[ob + x * p.bh]);
        changes = max(changes, vec4(select(vec2(0.0), vec2(1.0), v != row), select(vec2(0.0), vec2(1.0), v != column)));
    }
    high = all_max(high, li);
    changes = all_max(changes, li);
    let mean = all_sum(sum, li).xy / f32(NN);
    // windows with only one grey value, or whose grey values change only in x or only in y: no vector
    let ok = used && all(changes > vec4(0.5)) && all(high.xy + high.zw > 1e-6 * max(abs(high.xy), abs(high.zw)));

    var squares = vec4<f32>(0.0);
    for (var i = li; i < NN; i += 256u) {
        let v = z[i] - mean;
        z[i] = v;
        squares += vec4(v * v, 0.0, 0.0);
    }
    let scale = inverseSqrt(max(all_sum(squares, li).xy / f32(NN), vec2(1e-30)));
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

    // first peak
    var range = vec4<f32>(-1e30, 0.0, 1e30, 0.0);
    for (var i = li; i < NN; i += 256u) {
        let v = plane(i);
        range = better(range, vec4(v, f32(i), v, 0.0));
    }
    range = all_peak(range, li);
    let lowest = range.z;
    let base = select(0.0, lowest, p.first == 1u); // the mean of the correlation matrix is 0
    var best = range;
    if (p.weighted == 1u) {
        best = vec4<f32>(-1e30, 0.0, 1e30, 0.0);
        for (var i = li; i < NN; i += 256u) {
            let v = base + (plane(i) - base) * weight[i];
            best = better(best, vec4(v, f32(i), v, 0.0));
        }
        best = all_peak(best, li);
    }
    let i1 = u32(best.y);
    var f: array<f32, 5>;
    var n = neighbours(i1);
    for (var k = 0u; k < 5u; k++) {
        var v = plane(n[k]);
        if (p.weighted == 1u) { v = base + (v - base) * weight[n[k]]; }
        f[k] = v - best.z;
    }
    let one = fit(i1, f);

    // second peak: remove the first one, search again
    var two = Fit(NONE, NONE, 0.0);
    if (p.last == 1u) {
        let limited = p.first == 1u && p.weighted == 1u;
        var second = vec4<f32>(0.0, 0.0, 0.0, 0.0);
        for (var i = li; i < NN; i += 256u) {
            let y = i % N; let x = i / N;
            if (y == 0u || x == 0u || y == N - 1u || x == N - 1u) { continue; }
            let d = vec2(f32(x) - f32(i1 / N), f32(y) - f32(i1 % N));
            var v = (plane(i) - lowest) * (1.0 - exp(-dot(d, d) / (2.0 * one.width)));
            if (limited) { v *= weight[i]; }
            second = better(second, vec4(v, f32(i), 0.0, 0.0));
        }
        second = all_peak(second, li);
        if (second.x > 0.0) {
            let i2 = u32(second.y);
            n = neighbours(i2);
            for (var k = 0u; k < 5u; k++) {
                f[k] = plane(n[k]) - lowest;
                if (limited) { f[k] *= weight[n[k]]; }
            }
            two = fit(i2, f);
        }
    }
    if (li == 0u && used) {
        result[window] = select(vec4(NONE), vec4(one.x, one.y, two.x, two.y), ok);
    }
}
