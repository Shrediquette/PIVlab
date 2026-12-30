// FFT passes of the least squares matching (lsm.rs): preparation of a window, first and second peak. See windows.wgsl
struct Pass {
    step: u32, ny: u32, nx: u32, ay: u32, ax: u32, ah: u32,
    by: u32, bx: u32, bh: u32, first: u32, last: u32, weighted: u32,
}
@group(0) @binding(0) var<uniform> p: Pass;
@group(0) @binding(1) var<storage, read> a: array<f32>;
@group(0) @binding(2) var<storage, read> b: array<f32>;
@group(0) @binding(3) var<storage, read> weight: array<f32>;
@group(0) @binding(5) var<storage, read_write> result: array<vec4<f32>>;

// results of load for peaks
var<private> ok: bool;
var<private> coefficient: f32; // only in fft.wgsl, also offset, size, structured, keep and SHIFTS > 1
var<private> offset: f32;
var<private> size: f32;
var<private> structured: bool;

// correlation matrix, displacement 0 in the centre
fn plane(i: u32) -> f32 {
    let y = (i % N + N / 2u) % N;
    let x = (i / N + N / 2u) % N;
    return value(place(y, x)).x;
}

const NONE: f32 = 1e30; // = no result, NaN in gpu.rs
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

// Read a window, bring it to mean 0 and standard deviation 1
fn load(window: u32, s: u32, li: u32) {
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
        set_value(place(y, x), v);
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
    ok = ok && all(changes > vec4(0.5)) && all(high.xy + high.zw > 1e-6 * max(abs(high.xy), abs(high.zw)));

    var squares = vec4<f32>(0.0);
    for (var i = li; i < NN; i += 256u) {
        let k = place(i % N, i / N);
        let v = value(k) - mean;
        set_value(k, v);
        squares += vec4(v * v, 0.0, 0.0);
    }
    let scale = inverseSqrt(max(all_sum(squares, li).xy / f32(NN), vec2(1e-30)));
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
fn keep(s: u32, li: u32) {}
// Search the first and the second peak
fn peaks(window: u32, li: u32) {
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
    if (li == 0u && window < p.ny * p.nx) {
        result[window] = select(vec4(NONE), vec4(one.x, one.y, two.x, two.y), ok);
    }
}
