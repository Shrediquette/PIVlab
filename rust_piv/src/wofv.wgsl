// Optical flow: image term (Eq. 5 of the paper) and the search for its smallest value (wofv.rs) for all patches
struct Settings {
    n: u32,         // size of the patches
    size: u32,      // number of wavelet coefficients in a patch
    eta: f32,
    first: u32,     // position of the sums of "dots" in result
    results: u32,   // number of sums per patch
    a: u32,
    b: u32,
    c: u32,
}
@group(0) @binding(0) var<uniform> s: Settings;
@group(0) @binding(1) var<storage, read> commands: array<vec4<u32>>;
@group(0) @binding(2) var<storage, read> images: array<f32>;
@group(0) @binding(3) var<storage, read> valid: array<f32>;
@group(0) @binding(4) var<storage, read> v: array<f32>;
@group(0) @binding(5) var<storage, read_write> moved: array<f32>;
@group(0) @binding(6) var<storage, read_write> result: array<f32>;
@group(0) @binding(7) var<storage, read_write> vectors: array<f32>;

var<workgroup> sums: array<f32, 256>;

// natural logarithm, more exact than log()
fn ln(x: f32) -> f32 {
    let bits = bitcast<i32>(x);
    let e = (bits - 0x3f3504f3) >> 23u;
    let r = bitcast<f32>(bits - (e << 23u)) - 1.0;
    let z = r * r;
    var p = 7.0376836292e-2;
    p = p * r - 1.1514610310e-1;
    p = p * r + 1.1676998740e-1;
    p = p * r - 1.2420140846e-1;
    p = p * r + 1.4249322787e-1;
    p = p * r - 1.6668057665e-1;
    p = p * r + 2.0000714765e-1;
    p = p * r - 2.4999993993e-1;
    p = p * r + 3.3333331174e-1;
    let f = f32(e);
    return r + (p * r * z - 2.12194440e-4 * f - 0.5 * z) + 0.693359375 * f;
}

fn weights(t: f32) -> vec4<f32> {
    let r = 1.0 - t;
    let a = r * r * r / 6.0;
    let d = t * t * t / 6.0;
    let b = 2.0 / 3.0 - t * t * (2.0 - t) * 0.5;
    return vec4(a, b, 1.0 - a - b - d, d);
}

// grey value of the moved image. Outside: mirrored at the border
fn grey(base: u32, p: vec2<f32>) -> f32 {
    let n = f32(s.n);
    let q = n - abs(n - abs(p));
    let i = clamp(floor(q), vec2(0.0), vec2(n - 1.0));
    let a = weights(q.x - i.x);
    let b = weights(q.y - i.y);
    let size = s.n + 3u;
    var at = base + u32(i.y) * size + u32(i.x);
    var sum = 0.0;
    for (var k = 0u; k < 4u; k++) {
        sum += b[k] * dot(a, vec4(images[at], images[at + 1u], images[at + 2u], images[at + 3u]));
        at += size;
    }
    return sum;
}

@compute @workgroup_size(16, 16)
fn image(@builtin(workgroup_id) wid: vec3<u32>, @builtin(global_invocation_id) id: vec3<u32>, @builtin(local_invocation_index) l: u32) {
    let n = s.n;
    let nn = n * n;
    let patch_ = commands[id.z * 6u].x;
    let at = 2u * nn * patch_ + id.y * n + id.x;
    let move_ = vec2(v[at], v[at + nn]);
    let here = vec2<f32>(id.xy);
    let base = 2u * (n + 3u) * (n + 3u) * patch_;
    let a = grey(base, here - move_);
    let b = grey(base + (n + 3u) * (n + 3u), here + move_);
    let mask = valid[nn * patch_ + id.y * n + id.x];
    let d = (a - b) * mask;
    let d2 = d * d;
    let alpha = 0.5 * s.eta + sqrt(0.25 * s.eta * s.eta + 0.5 * d2);
    moved[at] = a + b;
    moved[at + nn] = -0.125 * d / alpha * mask;
    var value = 0.25 * (d2 / (2.0 * alpha) - s.eta * ln(alpha / s.eta) + alpha - s.eta);
    // trapezoidal rule: the border counts half
    if (id.x == 0u || id.x == n - 1u) { value *= 0.5; }
    if (id.y == 0u || id.y == n - 1u) { value *= 0.5; }
    sums[l] = value;
    workgroupBarrier();
    if (l < 16u) {
        for (var i = l + 16u; i < 256u; i += 16u) {
            value += sums[i];
        }
    }
    workgroupBarrier();
    if (l < 16u) {
        sums[l] = value;
    }
    workgroupBarrier();
    if (l == 0u) {
        for (var i = 1u; i < 16u; i++) {
            value += sums[i];
        }
        result[id.z * s.results + wid.y * (n / 16u) + wid.x] = value;
    }
}

// Vectors of a patch: 0 wavelet coefficients, 1 gradient, 2 new coefficients, 3 new gradient, 4 direction, 5 scaling,
// 6 ... 13 last steps, 14 ... 21 change of the gradient
const NEW: u32 = 2u;
const NEW_G: u32 = 3u;
const DIRECTION: u32 = 4u;
const SCALING: u32 = 5u;
const STEPS: u32 = 6u;
const CHANGES: u32 = 14u;

const DOTS: u32 = 39u;
var<workgroup> parts: array<array<f32, 39>, 64>;

// scalar products for the next direction
@compute @workgroup_size(64)
fn dots(@builtin(workgroup_id) wid: vec3<u32>, @builtin(local_invocation_index) l: u32) {
    let command = commands[wid.y * 6u];
    let stored = command.w;
    let base = command.x * 22u * s.size;
    var sum: array<f32, 39>;
    for (var i = wid.x * 4096u + l; i < min(s.size, (wid.x + 1u) * 4096u); i += 64u) {
        let at = base + i;
        let g = vectors[at + NEW_G * s.size];
        let y = g - vectors[at + s.size];
        let d = vectors[at + DIRECTION * s.size];
        let h = vectors[at + SCALING * s.size];
        sum[0] = max(sum[0], abs(g));
        sum[1] = max(sum[1], abs(d));
        sum[2] += d * g;
        sum[3] += d * y;
        sum[4] += y * h * y;
        sum[5] += g * h * g;
        sum[6] += y * h * g;
        for (var k = 0u; k < stored; k++) {
            let step = vectors[at + (STEPS + k) * s.size];
            let change = h * vectors[at + (CHANGES + k) * s.size];
            sum[7u + k] += step * g;
            sum[15u + k] += change * g;
            sum[23u + k] += step * y;
            sum[31u + k] += change * y;
        }
    }
    for (var k = 0u; k < DOTS; k++) {
        parts[l][k] = sum[k];
    }
    workgroupBarrier();
    if (l < DOTS) {
        var all = 0.0;
        for (var i = 0u; i < 64u; i++) {
            all = select(all + parts[i][l], max(all, parts[i][l]), l < 2u);
        }
        result[s.first + wid.y * s.results + wid.x * DOTS + l] = all;
    }
}

// Command: (patch, accept the last step, place for it (8: do not store), number of stored steps),
// (last step length, new step length, factor for the scaling, new direction), factors of the steps (8) and of the changes (8)
@compute @workgroup_size(256)
fn combine(@builtin(workgroup_id) wid: vec3<u32>, @builtin(local_invocation_index) l: u32) {
    let c = wid.y * 6u;
    let command = commands[c];
    let factors = bitcast<vec4<f32>>(commands[c + 1u]);
    let base = command.x * 22u * s.size;
    for (var i = wid.x * 4096u + l; i < min(s.size, (wid.x + 1u) * 4096u); i += 256u) {
        let at = base + i;
        var d = vectors[at + DIRECTION * s.size];
        if (command.y == 1u) {
            let g = vectors[at + NEW_G * s.size];
            if (command.z < 8u) {
                vectors[at + (STEPS + command.z) * s.size] = factors.x * d;
                vectors[at + (CHANGES + command.z) * s.size] = g - vectors[at + s.size];
            }
            vectors[at + s.size] = g;
            vectors[at] = vectors[at + NEW * s.size];
            var steps = 0.0;
            var changes = factors.z * g;
            for (var k = 0u; k < command.w; k++) {
                steps += bitcast<f32>(commands[c + 2u + k / 4u][k % 4u]) * vectors[at + (STEPS + k) * s.size];
                changes -= bitcast<f32>(commands[c + 4u + k / 4u][k % 4u]) * vectors[at + (CHANGES + k) * s.size];
            }
            d = -(steps + changes * vectors[at + SCALING * s.size]);
            vectors[at + DIRECTION * s.size] = d;
        }
        vectors[at + NEW * s.size] = vectors[at] + factors.y * d;
    }
}
