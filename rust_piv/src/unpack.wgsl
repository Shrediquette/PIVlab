// 8 or 16 bit image -> grey values 0..1, with a margin
struct Unpack { h: u32, w: u32, pad: u32, bits: u32, start: u32, low: f32, first: u32, columns: u32 }
// h, w: size without margin, start: first 32 bit number of the image, low: value of the margin
// Part of the image: first pixel column (with margin), number of columns. source contains only the columns of this part
@group(0) @binding(0) var<uniform> p: Unpack;
@group(0) @binding(1) var<storage, read> source: array<u32>;
@group(0) @binding(3) var<storage, read_write> target_image: array<f32>;

@compute @workgroup_size(8, 8)
fn unpack(@builtin(global_invocation_id) id: vec3<u32>) {
    let h = p.h + 2u * p.pad;
    if (id.x >= h || id.y >= p.columns) { return; }
    let y = id.x - p.pad; let x = id.y + p.first - p.pad; // in the margin: too large (unsigned)
    var v = p.low;
    if (y < p.h && x < p.w) {
        let i = y + (x - (max(p.first, p.pad) - p.pad)) * p.h;
        let each = 32u / p.bits; // values per number
        v = f32(extractBits(source[p.start + i / each], i % each * p.bits, p.bits)) / f32((1u << p.bits) - 1u);
    }
    target_image[id.x + id.y * h] = v;
}
