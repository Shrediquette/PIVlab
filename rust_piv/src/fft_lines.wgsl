// FFT of all columns or all rows of several N x N matrices, for large_windows.wgsl. One workgroup: LINES lines.
// Added in front by gpu.rs: N, M (size of the FFT that is calculated), K, LOG, THREE (M = K or 3 K, log2(K)), LINES,
// SIZE (LINES * M). M = N if N is 2^a or 3 * 2^a. Otherwise (Bluestein): the FFT is written as a convolution, which is
// calculated with larger FFTs (M is a power of two, at least 2 N - 1)
struct Lines { count: u32, rows: u32, back: u32, each: u32 }
// count: number of lines, rows: rows instead of columns, back: inverse FFT
// each: lines per matrix. N, or only the lines that are needed: the first ones, inverse FFT: one half at the start, one at the end
@group(0) @binding(0) var<uniform> p: Lines;
@group(0) @binding(1) var<storage, read_write> z: array<vec2<f32>>;
@group(0) @binding(2) var<storage, read> tw: array<vec2<f32>>; // M / 2 factors, chirp (N), filter (M)
var<workgroup> t: array<vec2<f32>, SIZE>;

fn mul(a: vec2<f32>, b: vec2<f32>) -> vec2<f32> {
    return vec2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x);
}
fn conj_if(v: vec2<f32>, yes: bool) -> vec2<f32> { return select(v, vec2(v.x, -v.y), yes); }

// column or row of this line
fn place(line: u32) -> u32 {
    let l = line % p.each;
    return select(l, l + N - p.each, p.back == 1u && l >= p.each / 2u);
}

// bit-reversed order -> normal order
fn collect(li: u32, conjugate: bool) {
    for (var s = 0u; s < LOG; s++) {
        for (var j = li; j < SIZE / 2u; j += 256u) {
            let k = j % (K / 2u); let half = 1u << s;
            let lo = k & (half - 1u);
            let i0 = (((k - lo) << 1u) | lo) + j / (K / 2u) * K;
            let v = mul(t[i0 + half], conj_if(tw[(lo << (LOG - 1u - s)) * (M / K)], conjugate));
            let u = t[i0];
            t[i0] = u + v;
            t[i0 + half] = u - v;
        }
        workgroupBarrier();
    }
}
// M = 3 K: the FFT of a line from the FFTs of its values 0 3 6 .., 1 4 7 .., 2 5 8 ..
fn three(li: u32, conjugate: bool) {
    for (var j = li; j < SIZE / 3u; j += 256u) {
        let k = j % K; let i = j / K * M + k;
        let w = conj_if(tw[k], conjugate);
        let a = t[i];
        let b = mul(t[i + K], w);
        let c = mul(t[i + 2u * K], mul(w, w));
        let d = b - c;
        let e = a - 0.5 * (b + c);
        let f = 0.8660254 * select(vec2(d.y, -d.x), vec2(-d.y, d.x), conjugate);
        t[i] = a + b + c;
        t[i + K] = e + f;
        t[i + 2u * K] = e - f;
    }
    workgroupBarrier();
}
// normal order -> bit-reversed order (only M = K)
fn spread(li: u32) {
    for (var q = 0u; q < LOG; q++) {
        let s = LOG - 1u - q;
        for (var j = li; j < SIZE / 2u; j += 256u) {
            let k = j % (K / 2u); let half = 1u << s;
            let lo = k & (half - 1u);
            let i0 = (((k - lo) << 1u) | lo) + j / (K / 2u) * K;
            let u = t[i0]; let v = t[i0 + half];
            t[i0] = u + v;
            t[i0 + half] = mul(u - v, tw[lo << (LOG - 1u - s)]);
        }
        workgroupBarrier();
    }
}

@compute @workgroup_size(256)
fn main(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) li: u32) {
    let first = (group.x + group.y * 32768u) * LINES;
    let back = p.back == 1u;
    for (var i = li; i < SIZE; i += 256u) {
        let line = first + i / M; let k = i % M;
        var v = vec2(0.0);
        if (k < N && line < p.count) {
            let l = place(line);
            v = z[line / p.each * N * N + select(k + l * N, l + k * N, p.rows == 1u)];
        }
        if (M == N) {
            let part = M / K;
            t[i - k + k % part * K + (reverseBits(k / part) >> (32u - LOG))] = v;
        } else {
            t[i] = select(vec2(0.0), mul(conj_if(v, back), tw[M / 2u + k % N]), k < N);
        }
    }
    workgroupBarrier();
    if (M == N) {
        collect(li, back);
        if (THREE) { three(li, back); }
    } else {
        spread(li);
        for (var i = li; i < SIZE; i += 256u) { t[i] = mul(t[i], tw[M / 2u + N + i % M]); }
        workgroupBarrier();
        collect(li, true);
    }
    for (var i = li; i < SIZE; i += 256u) {
        let line = first + i / M; let k = i % M;
        if (k >= N || line >= p.count) { continue; }
        var v = t[i];
        if (M != N) { v = conj_if(mul(v, tw[M / 2u + k]), back); }
        let l = place(line);
        z[line / p.each * N * N + select(k + l * N, l + k * N, p.rows == 1u)] = v;
    }
}
