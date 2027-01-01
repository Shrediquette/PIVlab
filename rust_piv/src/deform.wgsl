// Image 2 enlarged to twice the size (piv.enlarge_image), and read at the displaced positions
struct Deform {
    step: u32, ny: u32, nx: u32, y0: u32, x0: u32, ih: u32, iw: u32, spline: u32,
    h: u32, w: u32, start: u32, edge: u32, column: u32, sx: u32, sw: u32, unused: u32, kernel: array<vec4<f32>, 2>,
}
// part of a large image: column = first column of vectors, source contains sw pixel columns, the first one is sx. ih, iw: whole image
// edge: outside of the image: 1 = value at its edge (with spline always), 0 = no result
@group(0) @binding(0) var<uniform> p: Deform;
@group(0) @binding(1) var<storage, read> source: array<f32>; // image 2, or the enlarged image
@group(0) @binding(2) var<storage, read> uv: array<vec2<f32>>;
@group(0) @binding(3) var<storage, read_write> target_image: array<f32>; // displace: from p.start on

const M: i32 = 10; // margin of the enlarged image

fn mirrored(y: i32, x: i32) -> f32 {
    var r = abs(y - M); var c = abs(x - M);
    let h = i32(p.ih); let w = i32(p.iw);
    if (r >= h) { r = 2 * h - 2 - r; }
    if (c >= w) { c = 2 * w - 2 - c; }
    return source[u32(r + clamp(c - i32(p.sx), 0, i32(p.sw) - 1) * h)];
}

@compute @workgroup_size(8, 8)
fn enlarge(@builtin(global_invocation_id) id: vec3<u32>) {
    let h = 2u * (p.ih + 20u); let w = 2u * (p.sw + 20u);
    if (id.x >= h || id.y >= w) { return; }
    let y = i32(id.x / 2u); let x = i32(id.y / 2u + p.sx);
    let oy = id.x % 2u == 1u; let ox = id.y % 2u == 1u;
    var s = 0.0;
    // the outer pixels are never read
    if (y < 4 || x < 4 || y + 5 > i32(h / 2u) || x + 5 > i32(p.iw + 20u)) {
        s = 0.0;
    } else if (!oy && !ox) {
        s = mirrored(y, x);
    } else if (oy && !ox) {
        for (var i = 0; i < 8; i++) { s += p.kernel[i / 4][i % 4] * mirrored(y + i - 3, x); }
    } else if (!oy && ox) {
        for (var i = 0; i < 8; i++) { s += p.kernel[i / 4][i % 4] * mirrored(y, x + i - 3); }
    } else {
        for (var j = 0; j < 8; j++) {
            var c = 0.0;
            for (var i = 0; i < 8; i++) { c += p.kernel[i / 4][i % 4] * mirrored(y + i - 3, x + j - 3); }
            s += p.kernel[j / 4][j % 4] * c;
        }
    }
    target_image[id.x + id.y * h] = s;
}

fn node(r: u32, c: u32) -> vec2<f32> {
    return uv[clamp(r, 1u, p.ny) - 1u + (clamp(c, 1u, p.nx) - 1u) * p.ny];
}
fn cubic(t: f32) -> vec4<f32> {
    let t2 = t * t; let t3 = t2 * t;
    return 0.5 * vec4(-t3 + 2.0 * t2 - t, 3.0 * t3 - 5.0 * t2 + 2.0, -3.0 * t3 + 4.0 * t2 + t, t3 - t2);
}

@compute @workgroup_size(8, 8)
fn displace(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= p.h || id.y >= p.w) { return; }
    let r = id.x / p.step; let c = id.y / p.step + p.column;
    let t = vec2<f32>(id.xy % p.step) / f32(p.step);
    let left = mix(node(r, c), node(r + 1u, c), t.x);
    let right = mix(node(r, c + 1u), node(r + 1u, c + 1u), t.x);
    let d = mix(left, right, t.y);
    // whole pixels and the rest separately: more exact
    let whole = floor(d);
    let base = vec2<i32>(i32(p.x0 + id.y), i32(p.y0 + id.x)) + vec2<i32>(whole);
    let rest = d - whole;
    let size = vec2<i32>(i32(p.iw), i32(p.ih));
    var v = 0.0;
    var b = base; var f = rest;
    if (p.spline == 1u || p.edge == 1u) {
        if (b.x < 0) { b.x = 0; f.x = 0.0; }
        if (b.y < 0) { b.y = 0; f.y = 0.0; }
        if (b.x >= size.x - 1) { b.x = size.x - 1; f.x = 0.0; }
        if (b.y >= size.y - 1) { b.y = size.y - 1; f.y = 0.0; }
    }
    if (p.spline == 1u) {
        let two = 2.0 * f;
        let q = vec2<i32>(floor(two));
        let g = two - floor(two);
        let o = 2 * (b + M - vec2(i32(p.sx), 0)) + q - 1;
        let bh = 2 * (size.y + 2 * M);
        let wx = cubic(g.x); let wy = cubic(g.y);
        for (var j = 0; j < 4; j++) {
            let k = u32(o.y + (o.x + j) * bh);
            v += wx[j] * dot(wy, vec4(source[k], source[k + 1u], source[k + 2u], source[k + 3u]));
        }
    } else {
        let outside = b.x < 0 || b.y < 0 || b.x > size.x - 1 || b.y > size.y - 1
            || (b.x == size.x - 1 && f.x > 0.0) || (b.y == size.y - 1 && f.y > 0.0);
        if (outside) {
            v = -1e30;
        } else {
            let c = min(b, size - 2);
            let g = f + vec2<f32>(b - c);
            let k = u32(c.y + (c.x - i32(p.sx)) * size.y);
            v = mix(mix(source[k], source[k + 1u], g.y), mix(source[k + p.ih], source[k + p.ih + 1u], g.y), g.x);
        }
    }
    target_image[p.start + id.x + id.y * p.h] = v;
}
