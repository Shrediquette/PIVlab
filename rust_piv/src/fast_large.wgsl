// Instead of large_windows.wgsl, for the FFT of fast_fft.rs. start: mean values etc. (notes). Then fast_fft.rs: FFT of the columns (reads the
// images) and rows, square, FFT back (writes only the correlation: matrix). At last finish
struct Part { first: u32, shift: u32, count: u32 }
@group(0) @binding(4) var<storage, read_write> matrix: array<f32>;
@group(0) @binding(6) var<uniform> now: Part;
@group(0) @binding(7) var<storage, read_write> notes: array<vec4<f32>>; // 2 per window
@group(0) @binding(8) var<storage, read_write> product: array<f32>;
fn value(k: u32) -> vec2<f32> { return vec2(0.0, matrix[slot * NN + k]); }
fn product_at(i: u32) -> f32 { return product[slot * WW + i]; }
fn set_product(i: u32, v: f32) { product[slot * WW + i] = v; }

@compute @workgroup_size(256)
fn start(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) li: u32) {
    slot = group.x;
    let n = notes[2u * slot];
    ok = now.shift == 0u || n.x > 0.5;
    coefficient = n.y;
    size = n.w;
    structured = n.x > 0.1;
    storageBarrier();
    load(now.first + slot, now.shift, li);
    if (li == 0u) {
        notes[2u * slot] = vec4(select(select(0.0, 0.2, structured), 1.0, ok), coefficient, offset, size);
        notes[2u * slot + 1u] = vec4(mean, scale);
    }
}
@compute @workgroup_size(256)
fn keep_product(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) li: u32) {
    slot = group.x;
    keep(now.shift, li);
}
@compute @workgroup_size(256)
fn finish(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) li: u32) {
    slot = group.x;
    let n = notes[2u * slot];
    ok = n.x > 0.5; structured = n.x > 0.1; coefficient = n.y; offset = n.z; size = n.w;
    peaks(now.first + slot, li);
}
