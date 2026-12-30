// Windows that fit into the fast memory of a workgroup: one workgroup does everything for one window
@group(0) @binding(4) var<storage, read> tw: array<vec2<f32>>;
var<workgroup> z: array<vec2<f32>, NN>;
var<workgroup> product: array<f32, PRODUCT>;

fn rev(i: u32) -> u32 { return reverseBits(i) >> (32u - LOG); }
fn place(y: u32, x: u32) -> u32 { return rev(y) + rev(x) * N; }
fn value(k: u32) -> vec2<f32> { return z[k]; }
fn set_value(k: u32, v: vec2<f32>) { z[k] = v; }
fn product_at(i: u32) -> f32 { return product[i]; }
fn set_product(i: u32, v: f32) { product[i] = v; }

@compute @workgroup_size(256)
fn main(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) li: u32) {
    let window = group.x + group.y * 1024u;
    ok = window < p.ny * p.nx;
    for (var s = 0u; s < SHIFTS; s++) {
        load(window, s, li);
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
        multiply(li);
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
        if (SHIFTS > 1u) {
            keep(s, li);
            workgroupBarrier();
        }
    }
    peaks(window, li);
}
