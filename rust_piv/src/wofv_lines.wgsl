// Optical flow: wavelet transform of all lines of all patches (wavelet.rs), and the derivatives for the smoothness term.
// One workgroup calculates one line. SIZE: largest number of values in a line
struct Settings {
    m: u32,          // number of wavelet coefficients in a line
    k_in: u32,       // number of values in a line
    k_out: u32,
    kind: u32,       // up: 1 = the input contains wavelet coefficients. down: 0 = image, 1 = gradient of the image term, 2 = smoothness term
    r: u32,          // down: 2 = with the other filters
    add: u32,        // down: 1 = add the result to the gradient, and calculate the smoothness term
    factor: f32,
    result: u32,     // first value for the sums
    src: vec4<u32>,  // first value, distance between patches, components, lines
    dst: vec4<u32>,  // first value, distance between patches, components, lines
    step: u32,       // distance between the values of a line in the result
    x: u32,          // first value of the wavelet coefficients (add = 1)
    results: u32,    // number of sums per patch
    unused: u32,
}
@group(0) @binding(0) var<uniform> s: Settings;
@group(0) @binding(1) var<storage, read> commands: array<vec4<u32>>;
@group(0) @binding(2) var<storage, read> src: array<f32>;
@group(0) @binding(3) var<storage, read_write> dst: array<f32>;
@group(0) @binding(4) var<storage, read> rows: array<vec4<u32>>;
@group(0) @binding(5) var<storage, read> values: array<f32>;
@group(0) @binding(6) var<storage, read_write> result: array<f32>;

const G: u32 = 256u;
var<workgroup> x: array<f32, 2 * SIZE>;
var<workgroup> sums: array<f32, 256>;

// row i of a filter * values in x, first value: start
fn band(id: u32, i: u32, start: u32) -> f32 {
    let r = rows[rows[id].x + i];
    var sum = 0.0;
    for (var j = 0u; j < r.z; j++) {
        sum += values[r.y + j] * x[start + r.x + j];
    }
    return sum;
}

fn band_src(id: u32, i: u32, start: u32) -> f32 {
    let r = rows[rows[id].x + i];
    var sum = 0.0;
    for (var j = 0u; j < r.z; j++) {
        sum += values[r.y + j] * src[start + r.x + j];
    }
    return sum;
}

fn log_2(k: u32) -> u32 {
    return firstLeadingBit(k);
}

// wavelet coefficients or coarse signal -> signal
@compute @workgroup_size(256)
fn up(@builtin(workgroup_id) wid: vec3<u32>, @builtin(local_invocation_index) id: u32) {
    let patch_ = commands[wid.y / 2u * 6u].x;
    let c = wid.y % 2u;
    let first_in = s.src.x + patch_ * s.src.y + c * s.src.z + wid.x * s.src.w;
    let to = s.dst.x + patch_ * s.dst.y + c * s.dst.z + wid.x * s.dst.w;
    let first = select(s.k_in, 1u, s.kind == 1u);
    for (var i = id; i < first; i += G) {
        x[i] = src[first_in + i];
    }
    var now = 0u;
    for (var k = 2u * first; k <= s.k_out; k *= 2u) {
        workgroupBarrier();
        let level = 6u * log_2(k);
        let next = SIZE - now;
        for (var i = id; i < k; i += G) {
            var v = band(level + 4u, i, now);
            if (s.kind == 1u && k <= s.m) {
                v += band_src(level + 5u, i, first_in + k / 2u);
            }
            x[next + i] = v;
        }
        now = next;
    }
    workgroupBarrier();
    for (var i = id; i < s.k_out; i += G) {
        dst[to + i * s.step] = x[now + i] * s.factor;
    }
}

// component, order in y, order in x, factor: see Level::functional in wofv.rs
const TERMS = array<vec4<f32>, 10>(
    vec4(0.0, 4.0, 0.0, 16.0 / 9.0), vec4(0.0, 2.0, 2.0, 25.0 / 9.0), vec4(0.0, 0.0, 4.0, 1.0), vec4(1.0, 1.0, 3.0, 8.0 / 9.0), vec4(1.0, 3.0, 1.0, 6.0 / 9.0),
    vec4(1.0, 0.0, 4.0, 16.0 / 9.0), vec4(1.0, 2.0, 2.0, 25.0 / 9.0), vec4(1.0, 4.0, 0.0, 1.0), vec4(0.0, 3.0, 1.0, 8.0 / 9.0), vec4(0.0, 1.0, 3.0, 6.0 / 9.0));

fn load(patch_: u32, c: u32, line: u32, i: u32) -> f32 {
    let n = s.k_in;
    if (s.kind == 0u) {
        return src[s.src.x + patch_ * s.src.y + c * s.src.z + line * s.src.w + i];
    }
    if (s.kind == 1u) {
        // sum of both images, and weighted difference
        let base = s.src.x + patch_ * s.src.y;
        let at = base + line * n + i;
        let step = select(1u, n, c == 1u);
        let k = select(i, line, c == 1u);
        var d: f32;
        if (k == 0u) {
            d = -1.5 * src[at] + 2.0 * src[at + step] - 0.5 * src[at + 2u * step];
        } else if (k == n - 1u) {
            d = 0.5 * src[at - 2u * step] - 2.0 * src[at - step] + 1.5 * src[at];
        } else {
            d = 0.5 * (src[at + step] - src[at - step]);
        }
        return d * src[at + n * n];
    }
    var sum = 0.0;
    let base = s.src.x + patch_ * s.src.y + line * n;
    let d = 192u + 5u * log_2(s.m);
    for (var t = 0u; t < 5u; t++) {
        let term = TERMS[5u * c + t];
        let v = vec3<u32>(term.xyz);
        sum += term.w * band_src(d + v.z, i, base + (5u * v.x + v.y) * n * n);
    }
    return sum;
}

// signal -> wavelet coefficients
@compute @workgroup_size(256)
fn down(@builtin(workgroup_id) wid: vec3<u32>, @builtin(local_invocation_index) id: u32) {
    let patch_ = commands[wid.y / 2u * 6u].x;
    let c = wid.y % 2u;
    let to = s.dst.x + patch_ * s.dst.y + c * s.dst.z + wid.x * s.dst.w;
    let coefficients = s.x + patch_ * s.dst.y + c * s.dst.z + wid.x * s.dst.w;
    var sum = 0.0;
    for (var i = id; i < s.k_in; i += G) {
        x[i] = load(patch_, c, wid.x, i);
    }
    var now = 0u;
    for (var k = s.k_in; k >= 1u; k /= 2u) {
        workgroupBarrier();
        let level = 6u * log_2(k) + s.r;
        let next = SIZE - now;
        let half = max(k / 2u, 1u);
        for (var i = id; i < half; i += G) {
            // values for the result
            var v = 0.0;
            var at = i;
            if (k > 1u) {
                x[next + i] = band(level, i, now);
                if (k <= s.m) {
                    v = band(level + 1u, i, now);
                    at = half + i;
                }
            } else {
                v = x[now];
            }
            if (k <= s.m) {
                if (s.add == 1u) {
                    dst[to + at * s.step] += v;
                    sum += v * dst[coefficients + at * s.step];
                } else {
                    dst[to + at * s.step] = v;
                }
            }
        }
        now = next;
    }
    if (s.add == 1u) {
        sums[id] = sum;
        workgroupBarrier();
        if (id < 16u) {
            for (var i = id + 16u; i < 256u; i += 16u) {
                sum += sums[i];
            }
        }
        workgroupBarrier();
        if (id < 16u) {
            sums[id] = sum;
        }
        workgroupBarrier();
        if (id == 0u) {
            for (var i = 1u; i < 16u; i++) {
                sum += sums[i];
            }
            result[s.result + wid.y / 2u * s.results + c * s.m + wid.x] = 0.5 * sum;
        }
    }
}

// derivatives of the order 0 to 4 of the coarse signal
@compute @workgroup_size(256)
fn derive(@builtin(workgroup_id) wid: vec3<u32>, @builtin(local_invocation_index) id: u32) {
    let patch_ = commands[wid.y / 2u * 6u].x;
    let c = wid.y % 2u;
    let first_in = s.src.x + patch_ * s.src.y + c * s.src.z + wid.x * s.src.w;
    let to = s.dst.x + patch_ * s.dst.y + c * s.dst.z + wid.x * s.dst.w;
    let d = 192u + 5u * log_2(s.m);
    for (var i = id; i < 5u * s.m; i += G) {
        dst[to + i * s.step] = band_src(d + i / s.m, i % s.m, first_in);
    }
}
