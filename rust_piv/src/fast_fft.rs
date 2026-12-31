//! Shaders for the correlation of all algorithms (piv.rs, ensemble.rs, lsm.rs) on the graphics card. 4 to 16 values are calculated at once,
//! so there are only few steps through the shared memory.
//! Forward: normal order -> mixed up order, squared, back: mixed up order -> normal order. So nothing has to be sorted.
use std::fmt::Write;

/// Can n be divided into steps? Even, and no prime factor above 13
pub fn possible(n: usize) -> bool {
    n >= 8 && n % 2 == 0 && [2, 3, 5, 7, 11, 13].iter().fold(n, |mut n, p| { while n % p == 0 { n /= p } n }) == 1
}

/// Size of the FFT for a periodic correlation of windows of ia px. If ia is not possible: zeros around the window, and the matrix is
/// folded (one_plane in fast_windows.wgsl)
pub fn periodic_size(ia: usize) -> usize {
    if possible(ia) { return ia }
    let n = (2 * ia - 1).next_power_of_two().max(8);
    if n >= 16 && n / 4 * 3 >= 2 * ia - 1 { n / 4 * 3 } else { n }
}

/// Few steps, then small ones. The product is n
fn search(n: usize, largest: usize) -> Option<Vec<usize>> {
    if n == 1 { return Some(Vec::new()) }
    [16, 14, 13, 12, 11, 10, 8, 7, 6, 5, 4, 3, 2].into_iter().filter(|&r| r <= largest && n % r == 0)
        .filter_map(|r| search(n / r, r).map(|mut all| { all.insert(0, r); all }))
        .min_by_key(|all| (all.len(), all[0]))
}

/// Radix of every step, the product is n
fn radices(n: usize) -> Vec<usize> {
    if !n.is_power_of_two() && !(n % 3 == 0 && (n / 3).is_power_of_two()) {
        return search(n, 16).unwrap();
    }
    let first = if n % 3 == 0 { if n / 3 >= 16 && n / 12 < 16 { vec![12] } else { vec![6] } } else { vec![] };
    let mut rest = n / first.iter().product::<usize>().max(1);
    let mut all = Vec::new();
    while rest > 1 {
        let bits = rest.trailing_zeros();
        let r = match bits { 1..=4 => bits, 5 => 3, 6 => 3, _ => 4 };
        all.push(1 << r);
        rest >>= r;
    }
    all.extend(first);
    all.sort_by(|a, b| b.cmp(a));
    all
}

/// FFT of the variables x (at least 2). Result: names of the results in normal order
fn dft(code: &mut String, x: Vec<String>, back: bool, count: &mut usize) -> Vec<String> {
    let n = x.len();
    let mut new = |code: &mut String, value: String| {
        *count += 1;
        write!(code, "let v{count} = {value};\n").unwrap();
        format!("v{count}")
    };
    if n == 1 {
        return x;
    }
    if n == 3 {
        let sum = new(code, format!("{} + {}", x[1], x[2]));
        let d = new(code, format!("0.8660254037844386 * ({} - {})", x[1], x[2]));
        let e = new(code, format!("{} - 0.5 * {sum}", x[0]));
        let f = new(code, if back { format!("vec2(-{d}.y, {d}.x)") } else { format!("vec2({d}.y, -{d}.x)") });
        return vec![new(code, format!("{} + {sum}", x[0])), new(code, format!("{e} + {f}")), new(code, format!("{e} - {f}"))];
    }
    if n % 2 == 1 { // 5, 7, 11, 13: pairs of values from both ends
        let pairs: Vec<_> = (1..=n / 2).map(|j| (new(code, format!("{} + {}", x[j], x[n - j])), new(code, format!("{} - {}", x[j], x[n - j])))).collect();
        let mut y = vec![String::new(); n];
        y[0] = new(code, pairs.iter().fold(x[0].clone(), |all, (s, _)| all + " + " + s));
        for k in 1..=n / 2 {
            let (mut e, mut f) = (x[0].clone(), String::from("vec2(0.0)"));
            for (j, (s, d)) in pairs.iter().enumerate() {
                let (sin, cos) = (2.0 * std::f64::consts::PI * ((j + 1) * k % n) as f64 / n as f64).sin_cos();
                write!(e, " + ({cos:.17}) * {s}").unwrap();
                write!(f, " + ({sin:.17}) * {d}").unwrap();
            }
            let (e, f) = (new(code, e), new(code, f));
            let f = new(code, if back { format!("vec2(-{f}.y, {f}.x)") } else { format!("vec2({f}.y, -{f}.x)") });
            y[k] = new(code, format!("{e} + {f}"));
            y[n - k] = new(code, format!("{e} - {f}"));
        }
        return y;
    }
    let half = n / 2;
    let (mut s, mut d) = (Vec::new(), Vec::new());
    for i in 0..half {
        let (a, b) = (&x[i], &x[i + half]);
        s.push(new(code, format!("{a} + {b}")));
        let v = new(code, format!("{a} - {b}"));
        let angle = 2.0 * std::f64::consts::PI * i as f64 / n as f64 * if back { 1.0 } else { -1.0 };
        let (sin, cos) = angle.sin_cos();
        d.push(if i == 0 { v } else if 4 * i == n {
            new(code, if back { format!("vec2(-{v}.y, {v}.x)") } else { format!("vec2({v}.y, -{v}.x)") })
        } else if 8 * i == n || 8 * i == 3 * n {
            // (+-1 +- i) / sqrt(2)
            let (c, s) = (if cos > 0.0 { "" } else { "-" }, if sin > 0.0 { "" } else { "-" });
            let (cs, ss) = (format!("{c}{v}.x {} {v}.y", if sin > 0.0 { "-" } else { "+" }), format!("{s}{v}.x {} {v}.y", if cos > 0.0 { "+" } else { "-" }));
            new(code, format!("0.7071067811865476 * vec2({cs}, {ss})"))
        } else {
            new(code, format!("mul({v}, vec2({cos:.17}, {sin:.17}))"))
        });
    }
    let (even, odd) = (dft(code, s, back, count), dft(code, d, back, count));
    even.into_iter().zip(odd).flat_map(|(a, b)| [a, b]).collect()
}

/// One step for one butterfly: read the values, FFT, write. t: number of the butterfly in the line (variable in the shader)
/// read, write: code for position -> value, (position, value) -> statement
struct Step { n: usize, len: usize, r: usize }
impl Step {
    fn code(&self, back: bool, square: bool, read: &dyn Fn(&str) -> String, write: &dyn Fn(&str, &str) -> String) -> String {
        let &Step { n, len, r } = self;
        let m = len / r;
        let mut c = format!("let j = t % {m}u; let o = t / {m}u * {len}u + j;\n");
        let mut x: Vec<String> = Vec::new();
        for k in 0..r {
            let value = read(&format!("o + {}u", k * m));
            if back && k > 0 && m > 1 {
                writeln!(c, "let x{k} = mul({value}, tw[j * {}u].xy * vec2(1.0, -1.0));", k * n / len).unwrap();
            } else {
                writeln!(c, "let x{k} = {value};").unwrap();
            }
            x.push(format!("x{k}"));
        }
        let mut count = 0;
        let mut y = dft(&mut c, x, back && !square, &mut count);
        if square { // last step forwards, square, first step backwards
            y = y.iter().enumerate().map(|(k, v)| {
                writeln!(c, "let s{k} = vec2(({v}.x - {v}.y) * ({v}.x + {v}.y), 2.0 * {v}.x * {v}.y);").unwrap();
                format!("s{k}")
            }).collect();
            y = dft(&mut c, y, true, &mut count);
        }
        for (k, v) in y.iter().enumerate() {
            let value = if !back && !square && k > 0 && m > 1 { format!("mul({v}, tw[j * {}u].xy)", k * n / len) } else { v.clone() };
            writeln!(c, "{}", write(&format!("o + {}u", k * m), &value)).unwrap();
        }
        c
    }
}
fn steps(n: usize) -> Vec<Step> {
    let mut len = n;
    radices(n).into_iter().map(|r| { let s = Step { n, len, r }; len /= r; s }).collect()
}

/// With only one step, no factors are needed (binding 4 of the small windows)
pub fn needs_factors(n: usize) -> bool { radices(n).len() > 1 }

const MUL: &str = "fn mul(a: vec2<f32>, b: vec2<f32>) -> vec2<f32> { return vec2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x); }\n";

/// Windows per workgroup, None: does not fit into the memory of a workgroup
pub fn together(ia: usize, n: usize, shifts: usize, memory: usize) -> Option<usize> {
    let bytes = n * n * 8 + if shifts > 1 { ia * ia * 4 } else { 4 };
    if !possible(n) || n > 64 || bytes + 4096 + 256 > memory { return None }
    let mut g = 1;
    while g * 2 * bytes + 4096 + 256 <= memory && n * n / (256 / (2 * g)) <= 16 && 2 * g <= 32 { g *= 2 }
    Some(g)
}

/// End of the shader for small windows: one workgroup does everything for G windows (see head)
pub fn small(n: usize) -> String {
    let mut c = String::from("@group(0) @binding(4) var<uniform> tw: array<vec4<f32>, N>;
var<workgroup> z: array<vec2<f32>, NN * G>;
var<workgroup> product: array<f32, PRODUCT * G>;
fn value(k: u32) -> vec2<f32> { return z[slot * NN + k]; }
fn product_at(i: u32) -> f32 { return product[slot * PRODUCT + i]; }
fn set_product(i: u32, v: f32) { product[slot * PRODUCT + i] = v; }
@compute @workgroup_size(256)
fn main(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) thread: u32) {
    slot = thread / T; lane = slot * T;
    let li = thread % T;
    let window = (group.x + group.y * 1024u) * G + slot;
    ok = window < p.ny * p.nx;
    let base = slot * NN;
    for (var s = 0u; s < SHIFTS; s++) {
        load(window, s, li);
");
    let all = steps(n);
    let mut begin = true;
    let mut add = |s: &Step, rows: bool, back: bool, square: bool| {
        let address = |p: &str| if rows { format!("base + line + ({p}) * N") } else { format!("base + line * N + {p}") };
        let lines = n / s.r;
        write!(c, "for (var q = li; q < {}u; q += T) {{ let t = q % {lines}u; let line = q / {lines}u;\n{}}}\nworkgroupBarrier();\n", n * lines,
            s.code(back, square, &|p| if begin { format!("pixel(line * N + {p})") } else { format!("z[{}]", address(p)) }, &|p, v| format!("z[{}] = {v};", address(p)))).unwrap();
        begin = false;
    };
    let last = all.len() - 1;
    all.iter().for_each(|s| add(s, false, false, false));
    all[..last].iter().for_each(|s| add(s, true, false, false));
    add(&all[last], true, false, true);
    all[..last].iter().rev().for_each(|s| add(s, true, true, false));
    all.iter().rev().for_each(|s| add(s, false, true, false));
    c + "        if (SHIFTS > 1u) { keep(s, li); workgroupBarrier(); }
    }
    peaks(window, li);
}
"
}

#[derive(Clone, Copy, PartialEq)]
pub enum Kind { Columns, Rows, Back }

/// Lines per workgroup
pub fn lines_together(n: usize, memory: usize) -> usize {
    (4096.min(memory / 8) / n).max(1)
}

/// Large windows: FFT of columns (from the images), FFT of rows + square + inverse FFT of rows, or inverse FFT of columns (only the correlation is kept)
/// head: see head, only for the columns
pub fn lines(n: usize, lines: usize, kind: Kind, head: &str) -> String {
    let columns = kind == Kind::Columns;
    let mut c = if columns { format!("{head}
struct Part {{ first: u32, shift: u32, count: u32 }}
@group(0) @binding(6) var<uniform> now: Part;
@group(0) @binding(7) var<storage, read_write> notes: array<vec4<f32>>;
fn value(k: u32) -> vec2<f32> {{ return vec2(0.0); }}
fn product_at(i: u32) -> f32 {{ return 0.0; }}
fn set_product(i: u32, v: f32) {{ }}
") } else { format!("struct Lines {{ count: u32, each: u32 }}\n@group(0) @binding(8) var<uniform> now: Lines;\n{MUL}") };
    write!(c, "@group(0) @binding(9) var<storage, read_write> z: array<vec2<f32>>;
@group(0) @binding(10) var<uniform> tw: array<vec4<f32>, {n}>;
{}var<workgroup> w: array<vec2<f32>, {}>;
@compute @workgroup_size(256)
fn main(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) li: u32) {{
    let first = (group.x + group.y * 32768u) * {lines}u;
", if kind == Kind::Back { "@group(0) @binding(11) var<storage, read_write> matrix: array<f32>;\n" } else { "" }, n * lines).unwrap();
    let each = if kind == Kind::Back { "now.each".to_string() } else { format!("{n}u") };
    let all = steps(n);
    let last = all.len() - 1;
    let list: Vec<(&Step, bool, bool)> = match kind {
        Kind::Columns => all.iter().map(|s| (s, false, false)).collect(),
        Kind::Back => all.iter().rev().map(|s| (s, true, false)).collect(),
        Kind::Rows => all[..last].iter().map(|s| (s, false, false)).chain([(&all[last], false, true)]).chain(all[..last].iter().rev().map(|s| (s, true, false))).collect(),
    };
    let stride = if kind == Kind::Rows { n } else { 1 };
    for (i, (s, back, square)) in list.iter().enumerate() {
        let (begin, end) = (i == 0, i + 1 == list.len());
        let per = n / s.r;
        // neighbouring threads read neighbouring values
        let order = if kind == Kind::Rows { format!("let t = q / {lines}u; let line = q % {lines}u;") } else { format!("let t = q % {per}u; let line = q / {per}u;") };
        write!(c, "for (var q = li; q < {}u; q += 256u) {{ {order}\n", lines * per).unwrap();
        if begin || end {
            write!(c, "let g = first + line; if (g >= now.count) {{ continue; }}\nlet l = g % {each}; let k = {};\nlet begin_at = g / {each} * {}u + k * {}u;\n",
                // zeros around the window: only the lines with small displacements are needed
                if kind == Kind::Back { format!("select(l, l + {n}u - {each}, l >= {each} / 2u)") } else { "l".into() }, n * n, if kind == Kind::Rows { 1 } else { n }).unwrap();
        }
        if begin && columns { c += "slot = g / N; find(now.first + slot, now.shift); let note = notes[2u * slot + 1u]; mean = note.xy; scale = note.zw;\n"; }
        c += &s.code(*back, *square, &|p| if begin && columns { format!("pixel(k * N + {p})") } else if begin { format!("z[begin_at + ({p}) * {stride}u]") } else { format!("w[line * {n}u + {p}]") },
            &|p, v| if end && kind == Kind::Back { format!("matrix[begin_at + {p}] = {v}.y;") } else if end { format!("z[begin_at + ({p}) * {stride}u] = {v};") } else { format!("w[line * {n}u + {p}] = {v};") });
        c += "}\n";
        if !end { c += "workgroupBarrier();\n"; }
    }
    c + "}\n"
}

/// First part of the shaders: constants, and the functions for loading and for the peaks
pub fn head(ia: usize, n: usize, fold: bool, shifts: usize, g: usize, end: &str) -> String {
    let t = 256 / g;
    format!("const FOLD: bool = {fold}; const N: u32 = {n}u; const NN: u32 = {}u; const W: u32 = {ia}u; const WW: u32 = {}u; const SHIFTS: u32 = {shifts}u; const PRODUCT: u32 = {}u; const G: u32 = {g}u; const T: u32 = {t}u; const T1: u32 = {}u;\n{MUL}{}{}",
        n * n, ia * ia, if shifts > 1 { ia * ia } else { 1 }, (t / 16).max(1), include_str!("fast_windows.wgsl"), end.replace("256u", "T"))
}

pub fn factors(n: usize) -> Vec<[f32; 4]> {
    (0..n).map(|k| { let (s, c) = (-2.0 * std::f64::consts::PI * k as f64 / n as f64).sin_cos(); [c as f32, s as f32, 0.0, 0.0] }).collect()
}
