// Large windows, and sizes that are not a power of two: the windows stay in the normal graphics memory. Some of them (Part)
// are calculated together: start, FFT of all columns and rows (fft_lines.wgsl), multiply_all, FFT back, finish.
// A thread never reads what another thread of the same step writes
struct Part { first: u32, shift: u32 }
@group(0) @binding(4) var<storage, read_write> z: array<vec2<f32>>;
@group(0) @binding(6) var<uniform> now: Part;
@group(0) @binding(7) var<storage, read_write> notes: array<vec4<f32>>; // of start for finish
@group(0) @binding(8) var<storage, read_write> product: array<f32>;
var<private> slot: u32; // number of the window in this part

fn place(y: u32, x: u32) -> u32 { return y + x * N; }
fn value(k: u32) -> vec2<f32> { return z[slot * NN + k]; }
fn set_value(k: u32, v: vec2<f32>) { z[slot * NN + k] = v; }
fn product_at(i: u32) -> f32 { return product[slot * WW + i]; }
fn set_product(i: u32, v: f32) { product[slot * WW + i] = v; }

@compute @workgroup_size(256)
fn start(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) li: u32) {
    slot = group.x;
    ok = now.shift == 0u || notes[slot].x > 0.5;
    coefficient = notes[slot].y;
    size = notes[slot].w;
    structured = notes[slot].x > 0.1;
    storageBarrier();
    load(now.first + slot, now.shift, li);
    if (li == 0u) { notes[slot] = vec4(select(select(0.0, 0.2, structured), 1.0, ok), coefficient, offset, size); }
}
@compute @workgroup_size(256)
fn multiply_all(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) li: u32) {
    slot = group.x;
    multiply(li);
}
@compute @workgroup_size(256)
fn keep_product(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) li: u32) {
    slot = group.x;
    keep(now.shift, li);
}
@compute @workgroup_size(256)
fn finish(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) li: u32) {
    slot = group.x;
    let n = notes[slot];
    ok = n.x > 0.5; structured = n.x > 0.1; coefficient = n.y; offset = n.z; size = n.w;
    peaks(now.first + slot, li);
}
