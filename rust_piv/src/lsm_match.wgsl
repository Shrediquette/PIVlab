// Least squares matching: weighted sums in y direction, then in x direction, then the 6 equations of every vector
struct Match {
    h: u32, w: u32,
    bin: u32,       // sums of bin x bin pixels
    columns: u32,   // w / bin
    rows: u32,      // vectors in y direction in this part
    first: u32,     // first of them
    ny: u32,
    ly: u32, lx: u32, // number of weights per window
    masked: u32,
}
@group(0) @binding(0) var<uniform> p: Match;
@group(0) @binding(1) var<storage, read> pixels: array<vec4<f32>>;
// for every vector: first pixel, number of pixels, sum of the weights (f32)
@group(0) @binding(2) var<storage, read> window_y: array<vec4<u32>>;
@group(0) @binding(3) var<storage, read> weight_y: array<vec4<f32>>; // Gauss, Gauss * t, Gauss * t^2
@group(0) @binding(4) var<storage, read_write> part: array<f32>;
@group(0) @binding(5) var<storage, read> window_x: array<vec4<u32>>;
@group(0) @binding(6) var<storage, read> weight_x: array<vec4<f32>>;
@group(0) @binding(7) var<storage, read_write> result: array<vec4<f32>>;

const COMBOS: u32 = 18u;

@compute @workgroup_size(8, 8)
fn vertical(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= p.rows || id.y >= p.columns) { return; }
    let vector = p.first + id.x;
    let window = window_y[vector];
    var g0 = vec3<f32>(0.0); var g1 = vec3<f32>(0.0); var g2 = vec3<f32>(0.0); // Ix Ix, Ix Iy, Iy Iy with the 3 weights
    var d0 = vec2<f32>(0.0); var d1 = vec2<f32>(0.0);                         // Ix D, Iy D
    var rest = vec4<f32>(0.0);                                               // D D, A B, A A, B B
    var valid = 0.0;
    for (var j = 0u; j < window.y; j++) {
        let k = weight_y[vector * p.ly + j].xyz;
        var g = vec3<f32>(0.0); var d = vec2<f32>(0.0); var r = vec4<f32>(0.0); var count = 0.0;
        for (var c = 0u; c < p.bin; c++) {
            let x = id.y * p.bin + c;
            if (x >= p.w) { continue; }
            for (var b = 0u; b < p.bin; b++) {
                let y = (window.x + j) * p.bin + b;
                if (y >= p.h) { continue; }
                let v = pixels[y + x * p.h];
                if (v.x > 1e29) { continue; } // masked
                let e = v.x - v.y;
                g += v.zzw * v.zww;
                d += v.zw * e;
                r += vec4(e * e, v.x * v.y, v.x * v.x, v.y * v.y);
                count += 1.0;
            }
        }
        g0 += k.x * g; g1 += k.y * g; g2 += k.z * g;
        d0 += k.x * d; d1 += k.y * d;
        rest += k.x * r;
        valid += k.x * count;
    }
    let o = (id.y + id.x * p.columns) * COMBOS;
    part[o] = g0.x; part[o + 1u] = g0.y; part[o + 2u] = g0.z;
    part[o + 3u] = g1.x; part[o + 4u] = g1.y; part[o + 5u] = g1.z;
    part[o + 6u] = g2.x; part[o + 7u] = g2.y; part[o + 8u] = g2.z;
    part[o + 9u] = d0.x; part[o + 10u] = d0.y;
    part[o + 11u] = d1.x; part[o + 12u] = d1.y;
    part[o + 13u] = rest.x; part[o + 14u] = rest.y; part[o + 15u] = rest.z; part[o + 16u] = rest.w;
    part[o + 17u] = valid;
}

var<private> l: array<array<f32, 6>, 6>;

fn solution(right: array<f32, 6>) -> array<f32, 6> {
    var z = right;
    for (var i = 0; i < 6; i++) {
        for (var k = 0; k < i; k++) { z[i] -= l[i][k] * z[k]; }
        z[i] /= l[i][i];
    }
    for (var i = 5; i >= 0; i--) {
        for (var k = i + 1; k < 6; k++) { z[i] -= l[k][i] * z[k]; }
        z[i] /= l[i][i];
    }
    return z;
}

// dx dy variance r; without a result: 1e30
@compute @workgroup_size(8, 8)
fn solve(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= p.rows || id.y >= arrayLength(&window_x)) { return; }
    let window = window_x[id.y];
    // sums of the 3 products of the gradients with 1, x, y, x^2, x y, y^2
    var s: array<vec3<f32>, 6>;
    var r1 = vec2<f32>(0.0); var rx = vec2<f32>(0.0); var ry = vec2<f32>(0.0);
    var rest = vec4<f32>(0.0);
    var valid = 0.0;
    for (var j = 0u; j < window.y; j++) {
        let k = weight_x[id.y * p.lx + j].xyz;
        let o = (window.x + j + id.x * p.columns) * COMBOS;
        let g0 = vec3(part[o], part[o + 1u], part[o + 2u]);
        let g1 = vec3(part[o + 3u], part[o + 4u], part[o + 5u]);
        let g2 = vec3(part[o + 6u], part[o + 7u], part[o + 8u]);
        let d0 = vec2(part[o + 9u], part[o + 10u]);
        s[0] += k.x * g0; s[1] += k.y * g0; s[2] += k.x * g1;
        s[3] += k.z * g0; s[4] += k.y * g1; s[5] += k.x * g2;
        r1 += k.x * d0; rx += k.y * d0; ry += k.x * vec2(part[o + 11u], part[o + 12u]);
        rest += k.x * vec4(part[o + 13u], part[o + 14u], part[o + 15u], part[o + 16u]);
        valid += k.x * part[o + 17u];
    }
    let i = p.first + id.x + id.y * p.ny;
    var area = bitcast<f32>(window_y[p.first + id.x].z) * bitcast<f32>(window.z) * f32(p.bin * p.bin);
    if (p.masked == 1u) { area = max(valid, 1.0); }

    // unknown: displacement and its linear change in x and y
    var m: array<array<f32, 6>, 6>;
    var places = array<u32, 9>(0u, 1u, 2u, 1u, 3u, 4u, 2u, 4u, 5u);
    for (var r = 0u; r < 3u; r++) {
        for (var c = 0u; c < 3u; c++) {
            let v = s[places[r * 3u + c]];
            m[r][c] = v.x;
            m[r][c + 3u] = v.y;
            m[r + 3u][c] = v.y;
            m[r + 3u][c + 3u] = v.z;
        }
    }
    let right = array<f32, 6>(r1.x, rx.x, ry.x, r1.y, rx.y, ry.y);
    // Cholesky decomposition m = l * l'
    var ok = true;
    for (var r = 0; r < 6; r++) {
        m[r][r] += 1e-5;
        for (var c = 0; c <= r; c++) {
            var t = m[r][c];
            for (var k = 0; k < c; k++) { t -= l[r][k] * l[c][k]; }
            if (r == c) {
                if (!(t > 0.0)) { ok = false; t = 1.0; }
                l[r][r] = sqrt(t);
            } else {
                l[r][c] = t / l[c][c];
            }
        }
    }
    var z = solution(right);
    let one = solution(array<f32, 6>(1.0, 0.0, 0.0, 0.0, 0.0, 0.0));
    let two = solution(array<f32, 6>(0.0, 0.0, 0.0, 1.0, 0.0, 0.0));
    var explained = 0.0;
    for (var k = 0; k < 6; k++) { explained += z[k] * right[k]; }
    let variance = max(rest.x - explained, 0.0) / area * (one[0] + two[3]);
    var corr = 1e30;
    if (rest.z > 0.0 && rest.w > 0.0) { corr = rest.y / (sqrt(rest.z) * sqrt(rest.w)); }
    result[i] = select(vec4(1e30, 1e30, 1e30, corr), vec4(z[0], z[3], variance, corr), ok);
}
