// Whole images: deformation, correction of uneven light, gradients. Values are stored column by column.
struct Image {
    h: u32, w: u32,          // size of the result
    ih: u32, iw: u32,        // size of the images
    y0: u32, x0: u32,        // first pixel (deform)
    fine: u32,               // deform: 1 = the enlarged image is used
    gh: u32,                 // rows of the vector field (deform)
    n: u32,                  // window (light)
    flag: u32,               // light: there are areas with one grey value; gradients: there is a mask
    sx: u32,                 // part of a large image (deform): first pixel column that source contains
}
@group(0) @binding(0) var<uniform> p: Image;
@group(0) @binding(1) var<storage, read> source: array<f32>;
@group(0) @binding(2) var<storage, read_write> image: array<f32>;
// for every pixel row, then for every pixel column: weights of 4 vectors, number of the first one
struct Node { weight: vec4<f32>, first: u32 }
@group(0) @binding(3) var<storage, read> nodes: array<Node>;
@group(0) @binding(4) var<storage, read> field: array<vec2<f32>>;
@group(0) @binding(5) var<storage, read_write> sums: array<vec2<f32>>;
@group(0) @binding(6) var<storage, read> second: array<f32>;
@group(0) @binding(7) var<storage, read> masked: array<u32>;
@group(0) @binding(8) var<storage, read_write> pixels: array<vec4<f32>>;

const M: i32 = 10; // margin of the enlarged image

fn cubic(t: f32) -> vec4<f32> {
    let t2 = t * t; let t3 = t2 * t;
    return 0.5 * vec4(-t3 + 2.0 * t2 - t, 3.0 * t3 - 5.0 * t2 + 2.0, -3.0 * t3 + 4.0 * t2 + t, t3 - t2);
}

@compute @workgroup_size(8, 8)
fn deform(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= p.h || id.y >= p.w) { return; }
    let r = nodes[id.x]; let c = nodes[p.h + id.y];
    var d = vec2<f32>(0.0);
    for (var j = 0u; j < 4u; j++) {
        if (c.weight[j] == 0.0) { continue; }
        for (var i = 0u; i < 4u; i++) {
            if (r.weight[i] != 0.0) { d += c.weight[j] * r.weight[i] * field[r.first + i + (c.first + j) * p.gh]; }
        }
    }
    // whole pixels and the rest separately: more exact
    let whole = floor(d);
    let base = vec2<i32>(i32(p.x0 + id.y), i32(p.y0 + id.x)) + vec2<i32>(whole);
    let rest = d - whole;
    let size = vec2<i32>(i32(p.iw), i32(p.ih));
    var v = 0.0;
    if (p.fine == 1u) {
        var b = base; var f = rest;
        if (b.x < 0) { b.x = 0; f.x = 0.0; }
        if (b.y < 0) { b.y = 0; f.y = 0.0; }
        if (b.x >= size.x - 1) { b.x = size.x - 1; f.x = 0.0; }
        if (b.y >= size.y - 1) { b.y = size.y - 1; f.y = 0.0; }
        let two = 2.0 * f;
        let g = two - floor(two);
        let o = 2 * (b + M - vec2(i32(p.sx), 0)) + vec2<i32>(floor(two)) - 1;
        let bh = 2 * (size.y + 2 * M);
        let wx = cubic(g.x); let wy = cubic(g.y);
        for (var j = 0; j < 4; j++) {
            let k = u32(o.y + (o.x + j) * bh);
            v += wx[j] * dot(wy, vec4(source[k], source[k + 1u], source[k + 2u], source[k + 3u]));
        }
    } else {
        let outside = base.x < 0 || base.y < 0 || base.x > size.x - 1 || base.y > size.y - 1
            || (base.x == size.x - 1 && rest.x > 0.0) || (base.y == size.y - 1 && rest.y > 0.0);
        if (!outside) {
            let b = min(base, size - 2);
            let f = rest + vec2<f32>(base - b);
            let k = u32(b.y + (b.x - i32(p.sx)) * size.y);
            v = mix(mix(source[k], source[k + 1u], f.y), mix(source[k + p.ih], source[k + p.ih + 1u], f.y), f.x);
        }
    }
    image[id.x + id.y * p.h] = v;
}

// sums of n pixels in y direction: grey value and its square
@compute @workgroup_size(8, 8)
fn light_sums(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= p.h || id.y >= p.w) { return; }
    let first = u32(max(i32(id.x) - i32(p.n - 1u - p.n / 2u), 0));
    let last = min(id.x + p.n / 2u, p.h - 1u);
    let o = id.y * p.h;
    var s = vec2<f32>(0.0);
    for (var y = first; y <= last; y++) {
        let v = source[y + o];
        s += vec2(v, v * v);
    }
    sums[id.x + o] = s;
}

// subtract the local mean and divide by the local standard deviation
@compute @workgroup_size(8, 8)
fn light(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= p.h || id.y >= p.w) { return; }
    let before = i32(p.n - 1u - p.n / 2u);
    let y1 = u32(max(i32(id.x) - before, 0)); let y2 = min(id.x + p.n / 2u, p.h - 1u);
    let x1 = u32(max(i32(id.y) - before, 0)); let x2 = min(id.y + p.n / 2u, p.w - 1u);
    var s = vec2<f32>(0.0);
    for (var x = x1; x <= x2; x++) { s += sums[id.x + x * p.h]; }
    s /= f32((y2 - y1 + 1u) * (x2 - x1 + 1u));
    let i = id.x + id.y * p.h;
    var v = (source[i] - s.x) / sqrt(max(s.y - s.x * s.x, 1e-6));
    if (p.flag == 1u && abs(v) < 0.001) { v = 0.0; } // only rounding errors
    image[i] = v;
}

fn average(y: i32, x: i32) -> f32 {
    if (y < 0 || x < 0 || y >= i32(p.h) || x >= i32(p.w)) { return 0.0; }
    let i = u32(y) + u32(x) * p.h;
    return 0.5 * (source[i] + second[i]);
}

// both images and the derivatives of their average. Masked pixels: first value 1e30
@compute @workgroup_size(8, 8)
fn gradients(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= p.h || id.y >= p.w) { return; }
    let i = id.x + id.y * p.h;
    if (p.flag == 1u && ((masked[i / 4u] >> (8u * (i % 4u))) & 255u) != 0u) {
        pixels[i] = vec4(1e30, 0.0, 0.0, 0.0);
        return;
    }
    let k = vec3<f32>(45.0 / 60.0, -9.0 / 60.0, 1.0 / 60.0);
    let y = i32(id.x); let x = i32(id.y);
    var d = vec2<f32>(0.0);
    for (var j = 0; j < 3; j++) {
        d += k[j] * vec2(average(y, x + j + 1) - average(y, x - j - 1), average(y + j + 1, x) - average(y - j - 1, x));
    }
    pixels[i] = vec4(source[i], second[i], d);
}
