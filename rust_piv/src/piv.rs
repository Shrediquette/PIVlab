//! The passes of piv.piv_FFTmulti: deform image 2, correlate all windows, find the peaks.
use crate::gpu::{memory_needed_fft, Card, Images, Job};
use crate::grid::{Grid, Picture, Values};
use crate::vectors;
use rayon::prelude::*;
use rustfft::{num_complex::Complex32, Fft, FftPlanner};
use std::sync::Arc;

/// See the inputs of piv.piv_FFTmulti
pub struct Settings {
    /// window size of every pass (even numbers, the first one is the largest)
    pub windows: Vec<usize>,
    /// step of the first pass (later passes: half of the window)
    pub step: usize,
    /// accurate interpolation (true) or linear, in the passes before the last one
    pub spline: bool,
    pub spline_last: bool,
    /// last pass: zeros around the windows
    pub linear_correlation: bool,
    /// last pass: product of the correlation matrices of 5 shifted windows
    pub repeat: bool,
    /// repeat the last pass until the vectors change less than this
    pub repeat_last_pass: Option<f64>,
    pub mask_auto: bool,
    /// passes after the first one: search the peak only in the centre
    pub limited: bool,
    /// 2D Gauss fit instead of 2x3 points
    pub gauss_2d: bool,
    /// graphics card: large images in parts, for several workers (if the whole image does not fit: always)
    pub parts: bool,
}

impl Settings {
    /// PIVlab defaults
    pub fn new(windows: Vec<usize>, step: usize) -> Settings {
        Settings { windows, step, spline: false, spline_last: true, linear_correlation: false, repeat: false,
            repeat_last_pass: None, mask_auto: false, limited: true, gauss_2d: false, parts: false }
    }
}

pub const LAYERS: usize = 8;
pub struct Output {
    /// x, y, u, v, typevector, correlation coefficient, u and v of the second peak
    pub layers: [Grid; LAYERS],
    /// vectors that were discarded after the first pass [%]
    pub discarded: f32,
}

/// Position of the windows of one pass
pub struct Layout {
    pub ia: usize,
    pub step: usize,
    pub ny: usize,
    pub nx: usize,
    /// first pixel of the first window in the image with margin (0 = first pixel)
    pub y0: usize,
    pub x0: usize,
}

impl Layout {
    /// First pixel of window k in image 1 (h1 rows) and in image 2 (h2 rows). deformed: image 2 is only the part with the windows
    pub fn start(&self, k: usize, (dy, dx): (isize, isize), h1: usize, h2: usize, deformed: bool) -> (usize, usize) {
        let (iy, ix) = (k % self.ny * self.step, k / self.ny * self.step);
        let first = |h: usize| (self.y0 + iy).wrapping_add_signed(dy) + (self.x0 + ix).wrapping_add_signed(dx) * h;
        (first(h1), if deformed { iy + ix * h2 } else { first(h2) })
    }
}

pub fn layout(ia: usize, step: usize, h: usize, w: usize, pad: usize) -> Layout {
    let one = |n: usize| {
        let first = 1 + pad;
        let last = (step * ((n - 2 * pad) / step) + pad + 1).saturating_sub(ia);
        let count = last.saturating_sub(first) / step + 1;
        let shift = (n.saturating_sub(last).saturating_sub(first).saturating_sub(ia) + 1) / 2; // centre the grid
        (count, first + shift - 1)
    };
    let ((ny, y0), (nx, x0)) = (one(h), one(w));
    Layout { ia, step, ny, nx, y0, x0 }
}

pub const MARGIN: usize = 10;

/// The 8 weights for a position in the middle between two pixels
pub fn lanczos() -> [f32; 8] {
    let pi = std::f64::consts::PI;
    let mut k = [0.0f64; 8];
    for (i, v) in k.iter_mut().enumerate() {
        let x = i as f64 - 3.5;
        *v = (pi * x).sin() / (pi * x) * (pi * x / 4.0).sin() / (pi * x / 4.0);
    }
    let sum: f64 = k.iter().sum();
    k.map(|v| (v / sum) as f32)
}

/// piv.enlarge_image: twice the size, with a Lanczos filter
pub fn enlarge(img: &Grid) -> Grid {
    let mut big = Grid::default();
    enlarge_to(img, &mut big);
    big
}

/// The same. big: its memory is used again if it has the right size (new memory takes time)
pub fn enlarge_to(img: &Grid, big: &mut Grid) {
    let (h, w) = (img.h, img.w);
    let mirror = |i: usize, n: usize| {
        let k = i as isize - MARGIN as isize;
        let n = n as isize;
        (if k < 0 { -k } else if k >= n { 2 * n - 2 - k } else { k }) as usize
    };
    let k = lanczos();
    let (ch, cw) = (h + 2 * MARGIN, w + 2 * MARGIN);
    // the outer 4 pixels are never read by sample(): left at 0
    if (big.h, big.w) != (2 * ch, 2 * cw) {
        *big = Grid::new(2 * ch, 2 * cw);
    }
    big.d.par_chunks_mut(4 * ch).enumerate().for_each_init(
        || (vec![0.0f32; ch], vec![0.0f32; ch]),
        |(c, right), (x, out)| {
            let (even, odd) = out.split_at_mut(2 * ch);
            let load = |x: usize, c: &mut [f32]| {
                let s = img.col(mirror(x, w));
                for y in 0..MARGIN {
                    c[y] = s[mirror(y, h)];
                    c[h + MARGIN + y] = s[mirror(h + MARGIN + y, h)];
                }
                c[MARGIN..MARGIN + h].copy_from_slice(s);
            };
            let fill = |c: &[f32], out: &mut [f32]| {
                for y in 0..ch {
                    out[2 * y] = c[y];
                }
                for (win, o) in c.windows(8).zip(out[6..].chunks_exact_mut(2)) {
                    let mut s = 0.0;
                    for i in 0..8 {
                        s += k[i] * win[i];
                    }
                    o[1] = s;
                }
            };
            load(x, c);
            fill(c, even);
            if x >= 3 && x + 4 < cw {
                right.fill(0.0);
                for i in 0..8 {
                    load(x + i - 3, c);
                    for (r, v) in right.iter_mut().zip(c.iter()) {
                        *r += k[i] * v;
                    }
                }
                fill(right, odd);
            }
        },
    );
}

#[inline(always)]
pub fn cubic(t: f32) -> [f32; 4] {
    let (t2, t3) = (t * t, t * t * t);
    [0.5 * (-t3 + 2.0 * t2 - t), 0.5 * (3.0 * t3 - 5.0 * t2 + 2.0), 0.5 * (-3.0 * t3 + 4.0 * t2 + t), 0.5 * (t3 - t2)]
}

/// Cubic interpolation: 4 x 4 values of an image with h rows (o: the first one) and their weights in x and y direction
#[inline(always)]
pub fn cubic_at(image: &[f32], o: usize, h: usize, wx: [f32; 4], wy: [f32; 4]) -> f32 {
    let block = &image[o..o + 3 * h + 4];
    let mut s = [0.0f32; 4];
    for i in 0..4 {
        let part: &[f32; 4] = block[i * h..i * h + 4].try_into().unwrap();
        for j in 0..4 {
            s[j] += wx[i] * part[j];
        }
    }
    s[0] * wy[0] + s[1] * wy[1] + s[2] * wy[2] + s[3] * wy[3]
}

/// Repeated correlation: 4 more correlations with shifted windows (y, x)
pub fn shifts(step: usize, repeat: bool) -> Vec<(isize, isize)> {
    let ms = (step as isize + 2) / 4;
    if repeat { vec![(0, 0), (ms, -ms), (ms, ms), (-ms, -ms), (-ms, ms)] } else { vec![(0, 0)] }
}

/// Image 2 at the positions of the windows, moved by the displacement u, v (one value per vector) and by shift (y, x).
/// Outside of the image: big: value at the edge. Linear interpolation: value at the edge (edge = true) or NaN
pub fn deform(img: &Grid, big: Option<&Grid>, l: &Layout, u: &Grid, v: &Grid, shift: (isize, isize), edge: bool) -> Grid {
    let mut out = Grid::default();
    deform_to(img, big, l, u, v, shift, edge, &mut out);
    out
}

/// The same. out: its memory is used again if it has the right size
#[allow(clippy::too_many_arguments)]
pub fn deform_to(img: &Grid, big: Option<&Grid>, l: &Layout, u: &Grid, v: &Grid, shift: (isize, isize), edge: bool, out: &mut Grid) {
    let (h, w) = ((l.ny + 1) * l.step, (l.nx + 1) * l.step);
    if (out.h, out.w) != (h, w) {
        *out = Grid::new(h, w);
    }
    // displacement in one pixel column, one more vector at every side (the same value as at the edge)
    let column = |g: &Grid, x: usize, to: &mut [f32]| {
        let (c, t) = (x / l.step, (x % l.step) as f32 / l.step as f32);
        let node = |r: usize| {
            let r = r.clamp(1, l.ny) - 1;
            let a = g.at(r, c.clamp(1, l.nx) - 1);
            let b = g.at(r, (c + 1).clamp(1, l.nx) - 1);
            a + (b - a) * t
        };
        for (r, part) in to.chunks_exact_mut(l.step).enumerate() {
            let (a, b) = (node(r), node(r + 1));
            let d = (b - a) / l.step as f32;
            for (i, p) in part.iter_mut().enumerate() {
                *p = a + d * i as f32;
            }
        }
    };
    let (ih, iw) = (img.h, img.w);
    let (y0, x0) = (l.y0 as f32 + shift.0 as f32, l.x0 as f32 + shift.1 as f32);
    out.d.par_chunks_mut(h).enumerate().for_each_init(
        || (vec![0.0f32; h], vec![0.0f32; h]),
        |(du, dv), (x, col)| {
            column(u, x, du);
            column(v, x, dv);
            let px = x0 + x as f32;
            if let Some(big) = big {
                // piv.sample_enlarged: cubic interpolation in the enlarged image; outside: value at the edge (max / min also catch NaN)
                let (bh, m) = (big.h, MARGIN as f32);
                let data = &big.d[..];
                for y in 0..h {
                    let qx = 2.0 * ((px + du[y]).max(0.0).min((iw - 1) as f32) + m);
                    let qy = 2.0 * ((y0 + y as f32 + dv[y]).max(0.0).min((ih - 1) as f32) + m);
                    let (bx, by) = (qx as i32, qy as i32);
                    let (cx, cy) = (cubic(qx - bx as f32), cubic(qy - by as f32));
                    let o = (by as usize - 1) + (bx as usize - 1) * bh;
                    col[y] = cubic_at(data, o, bh, cx, cy);
                }
            } else {
                let data = &img.d[..];
                for y in 0..h {
                    let (mut qx, mut qy) = (px + du[y], y0 + y as f32 + dv[y]);
                    if edge {
                        (qx, qy) = (qx.max(0.0).min((iw - 1) as f32), qy.max(0.0).min((ih - 1) as f32));
                    }
                    if !(qx >= 0.0 && qy >= 0.0 && qx <= (iw - 1) as f32 && qy <= (ih - 1) as f32) {
                        col[y] = f32::NAN; // outside of the image, as interp2
                        continue;
                    }
                    let (bx, by) = ((qx as usize).min(iw - 2), (qy as usize).min(ih - 2));
                    let (tx, ty) = (qx - bx as f32, qy - by as f32);
                    let o = by + bx * ih;
                    let p = &data[o..o + ih + 2];
                    let a = p[0] + (p[1] - p[0]) * ty;
                    let b = p[ih] + (p[ih + 1] - p[ih]) * ty;
                    col[y] = a + (b - a) * tx;
                }
            }
        },
    );
}

/// Weights for the search of the first peak, displacement 0 in the centre
fn search_weight(ia: usize, first: bool, set: &Settings) -> Option<Vec<f32>> {
    if first {
        return if set.mask_auto { Some(centre_weight(ia)) } else { None };
    }
    if !set.limited || ia / 3 < 3 { None } else { Some(disk(ia, if set.mask_auto { 4 } else { ia / 3 })) }
}

/// Suppress the autocorrelation: weight 0 in the centre, higher around it (3 x 3 points)
pub fn centre_weight(ia: usize) -> Vec<f32> {
    let mut weight = vec![1.0; ia * ia];
    for y in 0..3usize {
        for x in 0..3usize {
            let d = (y as f64 - 1.0).powi(2) + (x as f64 - 1.0).powi(2);
            weight[ia / 2 - 1 + y + (ia / 2 - 1 + x) * ia] = (1.0 - (-d / (2.0 * 1.5 * 1.5)).exp()) as f32;
        }
    }
    weight
}

/// Share of every pixel that is inside of a disk (fspecial 'disk'), 1 = completely
pub fn disk(ia: usize, r: usize) -> Vec<f32> {
    let mut out = vec![0.0f32; ia * ia];
    let c = ia / 2;
    let rr = r as f64;
    for y in 0..=r {
        for x in 0..=r {
            let n = 4000;
            let area: f64 = (0..n).map(|i| {
                let px = (x as f64 - 0.5 + (i as f64 + 0.5) / n as f64).abs();
                if px >= rr { return 0.0 }
                let edge = (rr * rr - px * px).sqrt();
                (edge.min(y as f64 + 0.5) - (-edge).max(y as f64 - 0.5)).max(0.0)
            }).sum::<f64>() / n as f64;
            for (yy, xx) in [(c + y, c + x), (c + y, c - x), (c - y, c + x), (c - y, c - x)] {
                out[yy + xx * ia] = area as f32;
            }
        }
    }
    out
}

/// Result of one window: first peak, second peak, correlation coefficient
pub type Vector = [f32; 5];

/// The windows are scaled before the correlation, see Planes::two_windows
pub struct Level {
    /// value that the mean grey values would add to the correlation matrix
    pub offset: f32,
    /// standard deviation of window 1 x standard deviation of window 2
    pub size: f32,
}

pub struct Workspace {
    f: Vec<Complex32>,
    s: Vec<Complex32>,
    t: Vec<Complex32>,
    scratch: Vec<Complex32>,
    plane: Vec<f32>,
    limited: Vec<f32>,
    /// two_windows: has one of the windows only one grey value?
    pub constant: [bool; 2],
}

/// Correlation matrices of windows with ia x ia pixels
pub struct Planes {
    ia: usize,
    /// size of the FFT: ia, or larger with zeros around the windows (linear correlation)
    size: usize,
    forward: Arc<dyn Fft<f32>>,
    inverse: Arc<dyn Fft<f32>>,
}

struct Correlator<'a> {
    planes: Planes,
    weight: Option<&'a [f32]>,
    last: bool,
    first: bool,
    gauss_2d: bool,
}

/// The first columns of a matrix with n x n values become rows
fn transpose(from: &[Complex32], to: &mut [Complex32], n: usize, columns: usize) {
    const B: usize = 8;
    for x0 in (0..columns).step_by(B) {
        for y0 in (0..n).step_by(B) {
            for x in x0..(x0 + B).min(columns) {
                for y in y0..(y0 + B).min(n) {
                    to[x + y * n] = from[y + x * n];
                }
            }
        }
    }
}

pub fn range(a: &[f32]) -> (f32, f32) {
    let (mut lo, mut hi) = ([f32::INFINITY; 16], [f32::NEG_INFINITY; 16]);
    for c in a.chunks_exact(16) {
        for i in 0..16 {
            lo[i] = if c[i] < lo[i] { c[i] } else { lo[i] };
            hi[i] = if c[i] > hi[i] { c[i] } else { hi[i] };
        }
    }
    let (mut l, mut h) = (lo.iter().copied().fold(f32::INFINITY, f32::min), hi.iter().copied().fold(f32::NEG_INFINITY, f32::max));
    for &v in a.chunks_exact(16).remainder() {
        l = l.min(v);
        h = h.max(v);
    }
    (l, h)
}

impl Planes {
    pub fn new(planner: &mut FftPlanner<f32>, ia: usize, linear: bool) -> Planes {
        let mut size = ia;
        if linear {
            // only displacements up to ia / 2 are needed: 1.5 x the size is enough. Sizes 2^a * 3^b are fast
            let fast = |n: &usize| {
                let mut n = *n;
                while n % 2 == 0 { n /= 2 }
                while n % 3 == 0 { n /= 3 }
                n == 1
            };
            size = (3 * ia / 2..).find(fast).unwrap();
        }
        Planes { ia, size, forward: planner.plan_fft_forward(size), inverse: planner.plan_fft_inverse(size) }
    }

    pub fn workspace(&self) -> Workspace {
        let z = vec![Complex32::default(); self.size * self.size];
        let n = self.ia * self.ia;
        let len = self.forward.get_inplace_scratch_len().max(self.inverse.get_inplace_scratch_len());
        Workspace { f: z.clone(), s: z.clone(), t: z, scratch: vec![Complex32::default(); len], plane: vec![0.0; n], limited: vec![0.0; n], constant: [false; 2] }
    }

    /// Correlate two pairs of windows. a, b: image and index of the first pixel.
    /// All windows are brought to the same brightness first (mean 0, standard deviation 1). Then, the rounding errors of a
    /// bright window cannot disturb a dark one in the same FFT. This changes only the height of the correlation matrix.
    /// found: gets the number of the pair, its correlation matrix (largest possible value 1, displacement 0 in the centre),
    /// a buffer of the same size, and what the scaling has removed.
    /// Without a result (only one grey value, or outside of the image): not called
    pub fn two_windows(&self, a: &Grid, b: &Grid, at: &[(usize, usize)], ws: &mut Workspace,
        mut coefficients: Option<&mut [f32; 2]>, mut found: impl FnMut(usize, &[f32], &mut [f32], Level)) {
        let (n, m) = (self.ia, self.size);
        ws.s.fill(Complex32::default());
        let mut empty = [false; 2];
        let (mut offset, mut size) = ([0.0; 2], [0.0; 2]);
        for (k, &(oa, ob)) in at.iter().enumerate() {
            // both windows in one complex FFT: a = real part, b = imaginary part
            let f = &mut ws.f[..n * n];
            for x in 0..n {
                let ca = &a.d[oa + x * a.h..oa + x * a.h + n];
                let cb = &b.d[ob + x * b.h..ob + x * b.h + n];
                for ((f, &p), &q) in f[x * n..(x + 1) * n].iter_mut().zip(ca).zip(cb) {
                    *f = Complex32::new(p, q);
                }
            }
            if let Some(c) = coefficients.as_deref_mut() {
                c[k] = coefficient(f);
            }
            ws.constant[k] = !has_structure(f);
            if ws.constant[k] || is_stripe(f, n) {
                empty[k] = true; // no vector
                continue;
            }
            let mean;
            (mean, size[k]) = scale(f);
            if m > n {
                for x in (0..n).rev() {
                    ws.f.copy_within(x * n..(x + 1) * n, x * m);
                    ws.f[x * m + n..(x + 1) * m].fill(Complex32::default());
                }
                ws.t.fill(Complex32::default());
            } else {
                offset[k] = mean; // the linear correlation is calculated without the mean values
            }
            self.forward.process_with_scratch(&mut ws.f[..n * m], &mut ws.scratch);
            transpose(&ws.f, &mut ws.t, m, n);
            self.forward.process_with_scratch(&mut ws.t, &mut ws.scratch);
            // conj(A) * B from the combined spectrum; second pair: times i
            for y in 0..m {
                let my = (m - y) % m;
                for x in 0..m {
                    let z = ws.t[x + y * m];
                    let w = ws.t[(m - x) % m + my * m].conj();
                    let (p, q) = (z + w, z - w); // 2 A, 2i B
                    let r = p.conj() * q; // 4i conj(A) B
                    let s = &mut ws.s[x + y * m];
                    if k == 0 {
                        s.re += r.im;
                        s.im -= r.re;
                    } else {
                        *s += r;
                    }
                }
            }
        }
        if empty[..at.len()].iter().all(|&e| e) {
            return;
        }
        self.inverse.process_with_scratch(&mut ws.s, &mut ws.scratch);
        transpose(&ws.s, &mut ws.t, m, m);
        let half = n / 2;
        self.inverse.process_with_scratch(&mut ws.t[..half * m], &mut ws.scratch);
        self.inverse.process_with_scratch(&mut ws.t[(m - half) * m..], &mut ws.scratch);
        let factor = 1.0 / (4 * m * m * n * n) as f32;
        for k in (0..at.len()).filter(|&k| !empty[k]) {
            for x in 0..n {
                let from = &ws.t[(x + m - half) % m * m..][..m];
                let to = &mut ws.plane[x * n..(x + 1) * n];
                for (part, source) in [(0, m - half), (half, 0)] {
                    let (t, f) = (&mut to[part..part + half], &from[source..source + half]);
                    if k == 0 {
                        for (t, f) in t.iter_mut().zip(f) { *t = f.re * factor }
                    } else {
                        for (t, f) in t.iter_mut().zip(f) { *t = f.im * factor }
                    }
                }
            }
            found(k, &ws.plane, &mut ws.limited, Level { offset: offset[k], size: size[k] });
        }
    }
}

impl Correlator<'_> {
    /// a, b: images. deformed: image 2 at the positions of the windows, for every shift (empty in the first pass)
    fn all_windows(&self, a: &Grid, b: &Grid, deformed: &[Grid], l: &Layout, shifts: &[(isize, isize)], found: &mut [Vector]) {
        let n = l.ia * l.ia;
        found.par_chunks_mut(2).enumerate().with_min_len(16).for_each_init(
            || (self.planes.workspace(), vec![0.0f32; if shifts.len() > 1 { 2 * n } else { 0 }]),
            |(ws, product), (pair, out)| {
                let mut coefficients = [f32::NAN; 2];
                let mut results = [0; 2];
                for (s, &(dy, dx)) in shifts.iter().enumerate() {
                    let second = deformed.get(s).unwrap_or(b);
                    let mut at = [(0, 0); 2];
                    for (k, p) in at[..out.len()].iter_mut().enumerate() {
                        *p = l.start(2 * pair + k, (dy, dx), a.h, second.h, !deformed.is_empty());
                    }
                    let coefficients = if s == 0 && self.last { Some(&mut coefficients) } else { None };
                    self.planes.two_windows(a, second, &at[..out.len()], ws, coefficients, |k, plane, buffer, level| {
                        if shifts.len() == 1 {
                            return self.peaks(plane, buffer, level.offset, &mut out[k]);
                        }
                        results[k] += 1;
                        for (p, &v) in product[k * n..(k + 1) * n].iter_mut().zip(plane) {
                            *p = if s == 0 { v } else { *p * v };
                        }
                    });
                }
                for (k, o) in out.iter_mut().enumerate() {
                    if shifts.len() > 1 && results[k] == shifts.len() {
                        self.peaks(&product[k * n..(k + 1) * n], &mut ws.limited, 0.0, o);
                    }
                    o[4] = coefficients[k];
                }
            },
        );
    }

    /// offset: see Level
    fn peaks(&self, plane: &[f32], limited: &mut [f32], offset: f32, out: &mut Vector) {
        let n = self.planes.ia;
        out[..4].fill(f32::NAN);
        let source: &[f32] = match self.weight {
            Some(w) => {
                // outside of the search area: mean value. First pass (weights against the autocorrelation): 0 - offset
                let rest = if self.first { -offset } else { plane.iter().map(|&v| v as f64).sum::<f64>() as f32 / (n * n) as f32 };
                for ((l, &p), &w) in limited.iter_mut().zip(plane).zip(w) {
                    *l = p * w + rest * (1.0 - w);
                }
                limited
            }
            None => plane,
        };
        let (lo, hi) = range(source);
        if !(hi > lo) {
            return;
        }
        let scaled = |v: f32| (v - lo) / (hi - lo) * 255.0;
        let i = source.iter().position(|&v| v == hi || scaled(v) == 255.0).unwrap();
        let (px, py, sigma) = fit(n, i, self.gauss_2d, |i| scaled(source[i]));
        (out[0], out[1]) = (px, py);
        if !self.last {
            return;
        }
        // second peak: remove the first one, search again (without the limited search area)
        let sigma = if sigma.is_finite() && sigma > 0.0 { sigma } else { (n / 2 - 1) as f32 / 3.0 };
        let plane = if self.first { source } else { plane };
        let (lo, hi) = if self.weight.is_some() && !self.first { range(plane) } else { (lo, hi) };
        let scaled = |v: f32| (v - lo) / (hi - lo) * 255.0;
        let (cy, cx) = ((i % n) as f32, (i / n) as f32);
        let mut g = [0.0f32; 256];
        let f = -1.0 / (2.0 * sigma * sigma);
        for (y, v) in g[..n].iter_mut().enumerate() {
            *v = (f * (y as f32 - cy).powi(2)).exp();
        }
        let border = if self.first { 0 } else { 1 };
        let (mut top, mut at) = (0.0f32, 0);
        for x in border..n - border {
            let gx = (f * (x as f32 - cx).powi(2)).exp();
            let c = &plane[x * n + border..(x + 1) * n - border];
            let gy = &g[border..n - border];
            let mut best = [0.0f32; 8];
            for (c, g) in c.chunks_exact(8).zip(gy.chunks_exact(8)) {
                for j in 0..8 {
                    let v = (c[j] - lo) * (1.0 - gx * g[j]);
                    best[j] = if v > best[j] { v } else { best[j] };
                }
            }
            let mut m = best.iter().copied().fold(0.0, f32::max);
            for (c, g) in c.chunks_exact(8).remainder().iter().zip(gy.chunks_exact(8).remainder()) {
                m = m.max((c - lo) * (1.0 - gx * g));
            }
            if m > top {
                top = m;
                at = x;
            }
        }
        if top > 0.0 {
            let gx = (f * (at as f32 - cx).powi(2)).exp();
            let mut best = (f32::NEG_INFINITY, 0);
            for y in border..n - border {
                let v = (plane[y + at * n] - lo) * (1.0 - gx * g[y]);
                if v > best.0 { best = (v, y) }
            }
            let (px, py, _) = fit(n, best.1 + at * n, self.gauss_2d, |i| scaled(plane[i]));
            (out[2], out[3]) = (px, py);
        }
    }
}

/// Gauss fit around the point i: displacement x, y and width. Peaks at the edge of the matrix: NaN
pub fn fit(n: usize, i: usize, two_d: bool, value: impl Fn(usize) -> f32) -> (f32, f32, f32) {
    let (y, x) = (i % n, i / n);
    if y == 0 || x == 0 || y == n - 1 || x == n - 1 {
        return (f32::NAN, f32::NAN, f32::NAN);
    }
    let limit = n as f32 / 2.0;
    let place = |p: usize, d: f32| {
        let d = p as f32 + d - limit;
        if d > limit { f32::NAN } else { d }
    };
    if two_d {
        // Nobach & Honkanen (2005), Experiments in Fluids 38: 511-515
        let (mut c10, mut c01, mut c11, mut c20, mut c02) = (0.0f32, 0.0f32, 0.0f32, 0.0f32, 0.0f32);
        for a in 0..3usize {
            for b in 0..3usize {
                let l = value(i + a * n + b - n - 1).ln();
                let (p, q) = (a as f32 - 1.0, b as f32 - 1.0); // x, y
                c10 += p * l / 6.0;
                c01 += q * l / 6.0;
                c11 += p * q * l / 4.0;
                c20 += (3.0 * p * p - 2.0) * l / 6.0;
                c02 += (3.0 * q * q - 2.0) * l / 6.0;
            }
        }
        let d = 4.0 * c20 * c02 - c11 * c11;
        let width = |c: f32| (-1.0 / (2.0 * c)).max(0.0).sqrt();
        return (place(x, (c11 * c01 - 2.0 * c10 * c02) / d), place(y, (c11 * c10 - 2.0 * c01 * c20) / d), width(c20).max(width(c02)));
    }
    let f0 = value(i).ln();
    let one = |p: usize, a: f32, b: f32| {
        let (f1, f2) = (a.ln(), b.ln());
        let c = 2.0 * f1 - 4.0 * f0 + 2.0 * f2;
        (place(p, (f1 - f2) / c), c)
    };
    let (dy, c) = one(y, value(i - 1), value(i + 1));
    let (dx, _) = one(x, value(i - n), value(i + n));
    (dx, dy, (-2.0 / c).max(0.0).sqrt())
}

/// Correlation coefficient. Blocks of 8 values are fast. If the window size is not a multiple of 4, 4 values remain
fn coefficient(f: &[Complex32]) -> f32 {
    let n = f.len() as f32;
    let rest = f.chunks_exact(8).remainder();
    let sum: Complex32 = f.chunks_exact(8).fold([Complex32::default(); 8], |mut s, c| {
        for i in 0..8 { s[i] += c[i] }
        s
    }).iter().chain(rest).sum();
    let (ma, mb) = (sum.re / n, sum.im / n);
    let (mut ab, mut aa, mut bb) = ([0.0f32; 8], [0.0f32; 8], [0.0f32; 8]);
    let mut add = |i: usize, c: Complex32| {
        let (a, b) = (c.re - ma, c.im - mb);
        ab[i] += a * b;
        aa[i] += a * a;
        bb[i] += b * b;
    };
    for c in f.chunks_exact(8) {
        for i in 0..8 { add(i, c[i]) }
    }
    rest.iter().enumerate().for_each(|(i, &c)| add(i, c));
    ab.iter().sum::<f32>() / (aa.iter().sum::<f32>() * bb.iter().sum::<f32>()).sqrt()
}

/// Does the grey value of a window change only in x or only in y (e.g. a straight edge)? Then, the correlation is a ridge
/// without a peak, and the displacement along the ridge is unknown. Rounding errors would look like a peak.
fn is_stripe(f: &[Complex32], n: usize) -> bool {
    let part = |c: &Complex32, k: usize| if k == 0 { c.re } else { c.im };
    (0..2).any(|k| {
        f.chunks_exact(n).all(|c| c.iter().all(|v| part(v, k) == part(&c[0], k)))
            || f.chunks_exact(n).all(|c| c.iter().zip(&f[..n]).all(|(v, w)| part(v, k) == part(w, k)))
    })
}

/// Subtract the mean and divide by the standard deviation, for both windows (real and imaginary part).
/// Result: product of the two mean values in the new unit, product of the standard deviations
fn scale(f: &mut [Complex32]) -> (f32, f32) {
    let n = f.len() as f32;
    let mean = f.iter().fold([0.0f64; 2], |s, c| [s[0] + c.re as f64, s[1] + c.im as f64]).map(|s| (s / n as f64) as f32);
    let (mut a, mut b) = (0.0f64, 0.0f64);
    for c in f.iter_mut() {
        *c = Complex32::new(c.re - mean[0], c.im - mean[1]);
        a += (c.re * c.re) as f64;
        b += (c.im * c.im) as f64;
    }
    let (a, b) = (((a / n as f64).sqrt() as f32).recip(), ((b / n as f64).sqrt() as f32).recip());
    for c in f.iter_mut() {
        *c = Complex32::new(c.re * a, c.im * b);
    }
    (mean[0] * a * mean[1] * b, 1.0 / a / b)
}

/// piv.clear_constant_windows: is there more than one grey value in both windows? And no NaN (outside of the image)
fn has_structure(f: &[Complex32]) -> bool {
    if !f.iter().fold([0.0f32; 2], |s, c| [s[0] + c.re, s[1] + c.im]).iter().all(|s| s.is_finite()) {
        return false;
    }
    let (mut lo, mut hi) = ([f32::INFINITY; 16], [f32::NEG_INFINITY; 16]);
    let mut add = |i: usize, c: Complex32| {
        for (k, v) in [(2 * i, c.re), (2 * i + 1, c.im)] {
            lo[k] = if v < lo[k] { v } else { lo[k] };
            hi[k] = if v > hi[k] { v } else { hi[k] };
        }
    };
    for c in f.chunks_exact(8) {
        for i in 0..8 { add(i, c[i]) }
    }
    f.chunks_exact(8).remainder().iter().enumerate().for_each(|(i, &c)| add(i, c));
    (0..2).all(|p| {
        let l = lo.iter().skip(p).step_by(2).copied().fold(f32::INFINITY, f32::min);
        let h = hi.iter().skip(p).step_by(2).copied().fold(f32::NEG_INFINITY, f32::max);
        h - l > 1e-6 * h.abs().max(l.abs())
    })
}

/// piv.piv_FFTmulti. masked: size of the images. card: graphics card, None = processor. Errors come only from the graphics card
pub fn analyse(image1: &Grid, image2: &Grid, masked: Option<&[bool]>, set: &Settings, card: Option<&mut Card>) -> Result<Output, String> {
    let [image1, image2] = [image1, image2].map(|g| Picture { h: g.h, w: g.w, values: Values::Single(&g.d) });
    analyse_pictures(&image1, &image2, masked, set, card)
}

pub fn analyse_pictures(image1: &Picture, image2: &Picture, masked: Option<&[bool]>, set: &Settings, mut card: Option<&mut Card>) -> Result<Output, String> {
    const MAX_REPETITIONS: usize = 6;
    let passes = set.windows.len();
    let pad = set.windows[0].div_ceil(2);
    let low = image1.low();
    let (h, w) = (image1.h + 2 * pad, image1.w + 2 * pad);
    // the graphics card makes the margin of 8 and 16 bit images itself
    let small = image1.small() && image2.small();
    let on_card = |card: &Card, pass: usize| card.supports_fft(set.windows[pass], pass + 1 == passes && set.linear_correlation);
    let memory = memory_needed_fft(h, w, set.repeat);
    let parts = card.as_deref().is_some_and(|c| c.in_parts((h, w), memory, set.parts));
    let needed = !small || card.as_deref().is_none_or(|c| !(0..passes).all(|p| on_card(c, p)));
    let [a, b] = [image1, image2].map(|image| if needed { image.with_margin(pad, low) } else { Grid::default() });
    let images = if small { Images::Small { images: [image1, image2], pad, low } } else { Images::Grids([&a, &b]) };
    let spline = |last: bool| if last { set.spline_last } else { set.spline };
    if let Some(card) = card.as_deref_mut().filter(|_| !parts) {
        let enlarged = (1..passes).any(|p| spline(p + 1 == passes));
        card.load(&images, enlarged, memory)?;
    }
    let mut big = Grid::default(); // enlarged image 2
    let mut planner = FftPlanner::new();
    let mut old: Option<Layout> = None;
    let (mut u, mut v) = (Grid::default(), Grid::default());
    let mut discarded = 0.0;
    let mut no_vectors = false; // e.g. black images: nothing to start the next pass with, all results are NaN
    let mut out: Vec<bool> = Vec::new(); // masked vectors
    let (mut pass, mut repetition, mut old_change) = (0, 0, 1.0f64);
    loop {
        let last = pass + 1 == passes;
        let ia = set.windows[pass];
        let l = layout(ia, if pass == 0 { set.step } else { ia / 2 }, h, w, pad);
        let n = l.ny * l.nx;
        let previous = if last && repetition > 0 { (u.clone(), v.clone()) } else { Default::default() };
        if let Some(o) = &old {
            vectors::validate(&mut u, &mut v);
            let lost = u.d.iter().filter(|a| a.is_nan()).count();
            if pass == 1 && repetition == 0 {
                discarded = (lost - out.iter().filter(|&&m| m).count().min(lost)) as f32 / u.d.len() as f32 * 100.0;
            }
            no_vectors |= lost == u.d.len();
            let s = if last { None } else { Some(4.0) };
            // vector positions of the new grid, in units of the old grid
            let position = |n: usize, new0: usize, old0: usize| -> Vec<f64> {
                (0..n).map(|i| ((new0 + i * l.step + ia / 2) as f64 - (old0 + o.ia / 2) as f64) / o.step as f64).collect()
            };
            let (qy, qx) = (position(l.ny, l.y0, o.y0), position(l.nx, l.x0, o.x0));
            let next = |g: &Grid| vectors::refine(&vectors::smooth(&vectors::inpaint(g, 4), s), &qy, &qx);
            (u, v) = rayon::join(|| next(&u), || next(&v));
        } else {
            u = Grid::new(l.ny, l.nx);
            v = Grid::new(l.ny, l.nx);
        }
        let shifts = &shifts(l.step, last && set.repeat)[..];
        let linear = last && set.linear_correlation;
        let weight = search_weight(ia, pass == 0, set);
        let field = if pass > 0 { Some((&u, &v)) } else { None };
        let mut found: Vec<Vector> = vec![[f32::NAN; 5]; n];
        if no_vectors {
        } else if let Some(card) = card.as_deref_mut().filter(|c| on_card(c, pass)) {
            found = card.fft_multi_pass(&Job { l: &l, field, spline: spline(last), weight: weight.as_deref(), last, linear, gauss_2d: set.gauss_2d, shifts, ensemble: None }, &images, parts)?;
        } else {
            if pass > 0 && spline(last) && big.d.is_empty() {
                big = enlarge(&b);
            }
            let deformed: Vec<Grid> = if pass == 0 { Vec::new() } else {
                shifts.iter().map(|&s| deform(&b, if spline(last) { Some(&big) } else { None }, &l, &u, &v, s, false)).collect()
            };
            let correlator = Correlator { planes: Planes::new(&mut planner, ia, linear), weight: weight.as_deref(), last, first: pass == 0, gauss_2d: set.gauss_2d };
            correlator.all_windows(&a, &b, &deformed, &l, shifts, &mut found);
        }
        out = vec![false; n];
        if let Some(m) = masked {
            for (i, out) in out.iter_mut().enumerate() {
                let (y, x) = (l.y0 + i % l.ny * l.step + ia / 2, l.x0 + i / l.ny * l.step + ia / 2);
                *out = y >= pad && x >= pad && y < pad + image1.h && x < pad + image1.w && m[y - pad + (x - pad) * image1.h];
                if *out {
                    found[i] = [f32::NAN, f32::NAN, f32::NAN, f32::NAN, 0.0];
                }
            }
        }
        if last { // no first peak: no second one
            found.iter_mut().for_each(|f| for k in 0..2 { if f[k].is_nan() { f[k + 2] = f32::NAN } });
        }
        let field = |k: usize, add: &Grid| Grid { h: l.ny, w: l.nx, d: found.iter().zip(&add.d).map(|(f, a)| f[k] + a).collect() };
        let second = if last { (field(2, &u), field(3, &v)) } else { Default::default() };
        (u, v) = (field(0, &u), field(1, &v));
        if !last {
            old = Some(l);
            pass += 1;
            continue;
        }
        repetition += 1;
        if let Some(limit) = set.repeat_last_pass.filter(|_| passes > 1 && repetition < MAX_REPETITIONS && !no_vectors) {
            // did the last repetition change the vectors less than the one before?
            let mut change = 0.0;
            if repetition > 1 {
                let all: Vec<f64> = (0..n).map(|i| ((previous.0.d[i] - u.d[i]).abs() + (previous.1.d[i] - v.d[i]).abs()) as f64).filter(|d| !d.is_nan()).collect();
                change = all.iter().sum::<f64>() / all.len() as f64;
            } else {
                old_change = 1.0;
            }
            let difference = (old_change - change).abs();
            old_change = change;
            if difference > limit {
                old = Some(l);
                continue;
            }
        }
        let (mut x, mut y, mut kind, mut corr) = (Grid::new(l.ny, l.nx), Grid::new(l.ny, l.nx), Grid::new(l.ny, l.nx), Grid::new(l.ny, l.nx));
        for i in 0..n {
            y.d[i] = (l.y0 + 1 + ia / 2 + i % l.ny * l.step) as f32 - pad as f32;
            x.d[i] = (l.x0 + 1 + ia / 2 + i / l.ny * l.step) as f32 - pad as f32;
            kind.d[i] = if out[i] { 0.0 } else { 1.0 };
            corr.d[i] = found[i][4];
        }
        return Ok(Output { layers: [x, y, u, v, kind, corr, second.0, second.1], discarded });
    }
}
