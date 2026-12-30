//! The passes of piv.piv_FFTmulti: deform image 2, correlate all windows, find the peaks.
use crate::gpu::Gpu;
use crate::grid::Grid;
use crate::vectors;
use rayon::prelude::*;
use rustfft::{num_complex::Complex32, Fft, FftPlanner};
use std::sync::Arc;

pub struct Settings {
    /// window size of every pass
    pub windows: Vec<usize>,
    /// step of the first pass (later passes: half of the window)
    pub step: usize,
    /// true: accurate interpolation in the last pass (PIVlab default), false: linear
    pub spline_last: bool,
}

pub struct Output {
    pub x: Grid,
    pub y: Grid,
    pub u: Grid,
    pub v: Grid,
    /// correlation coefficient
    pub corr: Grid,
    /// displacement of the second peak
    pub u2: Grid,
    pub v2: Grid,
}

/// Position and size of the vector grid of one pass
pub struct Layout {
    pub ia: usize,
    pub step: usize,
    pub ny: usize,
    pub nx: usize,
    /// first pixel of the first window in the image with margin (0 = first pixel)
    pub y0: usize,
    pub x0: usize,
}

pub fn layout(ia: usize, step: usize, h: usize, w: usize, pad: usize) -> Layout {
    let one = |n: usize| {
        let first = 1 + pad;
        let last = step * ((n - 2 * pad) / step) + pad + 1 - ia;
        let count = (last - first) / step + 1;
        let shift = (n.saturating_sub(last).saturating_sub(first).saturating_sub(ia) + 1) / 2; // centre the grid
        (count, first + shift - 1)
    };
    let ((ny, y0), (nx, x0)) = (one(h), one(w));
    Layout { ia, step, ny, nx, y0, x0 }
}

pub fn add_margin(a: &Grid, pad: usize, value: f32) -> Grid {
    let mut out = Grid { h: a.h + 2 * pad, w: a.w + 2 * pad, d: vec![value; (a.h + 2 * pad) * (a.w + 2 * pad)] };
    let h = out.h;
    out.d.par_chunks_mut(h).skip(pad).take(a.w).enumerate().for_each(|(x, c)| c[pad..pad + a.h].copy_from_slice(a.col(x)));
    out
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
    let (h, w) = (img.h, img.w);
    let mirror = |i: usize, n: usize| {
        let k = i as isize - MARGIN as isize;
        let n = n as isize;
        (if k < 0 { -k } else if k >= n { 2 * n - 2 - k } else { k }) as usize
    };
    let k = lanczos();
    let (ch, cw) = (h + 2 * MARGIN, w + 2 * MARGIN);
    // the outer 4 pixels are never read by sample(): left at 0
    let mut big = Grid::new(2 * ch, 2 * cw);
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
    big
}

#[inline(always)]
pub fn cubic(t: f32) -> [f32; 4] {
    let (t2, t3) = (t * t, t * t * t);
    [0.5 * (-t3 + 2.0 * t2 - t), 0.5 * (3.0 * t3 - 5.0 * t2 + 2.0), 0.5 * (-3.0 * t3 + 4.0 * t2 + t), 0.5 * (t3 - t2)]
}

/// Image 2 at the positions of the windows, moved by the displacement u, v (one value per vector)
fn deform(img: &Grid, big: Option<&Grid>, l: &Layout, u: &Grid, v: &Grid) -> Grid {
    let (h, w) = ((l.ny + 1) * l.step, (l.nx + 1) * l.step);
    let mut out = Grid::new(h, w);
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
    out.d.par_chunks_mut(h).enumerate().for_each_init(
        || (vec![0.0f32; h], vec![0.0f32; h]),
        |(du, dv), (x, col)| {
            column(u, x, du);
            column(v, x, dv);
            let px = (l.x0 + x) as f32;
            if let Some(big) = big {
                // piv.sample_enlarged: cubic interpolation in the enlarged image; outside: value at the edge (max / min also catch NaN)
                let (bh, m) = (big.h, MARGIN as f32);
                let data = &big.d[..];
                for y in 0..h {
                    let qx = 2.0 * ((px + du[y]).max(0.0).min((iw - 1) as f32) + m);
                    let qy = 2.0 * (((l.y0 + y) as f32 + dv[y]).max(0.0).min((ih - 1) as f32) + m);
                    let (bx, by) = (qx as i32, qy as i32);
                    let (cx, cy) = (cubic(qx - bx as f32), cubic(qy - by as f32));
                    let o = (by as usize - 1) + (bx as usize - 1) * bh;
                    let block = &data[o..o + 3 * bh + 4];
                    let mut s = [0.0f32; 4];
                    for i in 0..4 {
                        let part: &[f32; 4] = block[i * bh..i * bh + 4].try_into().unwrap();
                        for j in 0..4 {
                            s[j] += cx[i] * part[j];
                        }
                    }
                    col[y] = s[0] * cy[0] + s[1] * cy[1] + s[2] * cy[2] + s[3] * cy[3];
                }
            } else {
                let data = &img.d[..];
                for y in 0..h {
                    let (qx, qy) = (px + du[y], (l.y0 + y) as f32 + dv[y]);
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
    out
}

/// Limited peak search area: share of every pixel that is inside of a disk with radius ia/3 (fspecial 'disk')
pub fn disk_weight(ia: usize) -> Option<Vec<f32>> {
    if ia / 3 < 3 { None } else { Some(disk(ia, ia / 3)) }
}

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

pub struct Workspace {
    f: Vec<Complex32>,
    s: Vec<Complex32>,
    t: Vec<Complex32>,
    scratch: Vec<Complex32>,
    plane: Vec<f32>,
    limited: Vec<f32>,
}

/// Correlation matrices of windows with ia x ia pixels
pub struct Planes {
    pub ia: usize,
    /// true: bring all windows to the same brightness first. Then, the rounding errors of a bright window cannot disturb
    /// a dark one in the same FFT. The height of the correlation matrix changes, the peak positions stay the same
    pub scaled: bool,
    pub forward: Arc<dyn Fft<f32>>,
    pub inverse: Arc<dyn Fft<f32>>,
}

struct Correlator<'a> {
    planes: Planes,
    weight: Option<&'a [f32]>,
    last: bool,
    first: bool,
}

fn transpose(from: &[Complex32], to: &mut [Complex32], n: usize) {
    const B: usize = 8;
    for x0 in (0..n).step_by(B) {
        for y0 in (0..n).step_by(B) {
            for x in x0..(x0 + B).min(n) {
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
    pub fn workspace(&self) -> Workspace {
        let n = self.ia * self.ia;
        let z = vec![Complex32::default(); n];
        let len = self.forward.get_inplace_scratch_len().max(self.inverse.get_inplace_scratch_len());
        Workspace { f: z.clone(), s: z.clone(), t: z, scratch: vec![Complex32::default(); len], plane: vec![0.0; n], limited: vec![0.0; n] }
    }

    /// Correlate two pairs of windows. a, b: image and index of the first pixel
    /// found: gets the number of the pair and its correlation matrix (displacement 0 in the centre), and a buffer of the same size.
    /// Without a result (only one grey value): not called
    pub fn two_windows(&self, a: &Grid, b: &Grid, at: &[(usize, usize)], ws: &mut Workspace,
        mut coefficients: Option<&mut [f32; 2]>, mut found: impl FnMut(usize, &[f32], &mut [f32])) {
        let n = self.ia;
        ws.s.fill(Complex32::default());
        let mut empty = [false; 2];
        for (k, &(oa, ob)) in at.iter().enumerate() {
            // both windows in one complex FFT: a = real part, b = imaginary part
            for x in 0..n {
                let ca = &a.d[oa + x * a.h..oa + x * a.h + n];
                let cb = &b.d[ob + x * b.h..ob + x * b.h + n];
                for ((f, &p), &q) in ws.f[x * n..(x + 1) * n].iter_mut().zip(ca).zip(cb) {
                    *f = Complex32::new(p, q);
                }
            }
            if let Some(c) = coefficients.as_deref_mut() {
                c[k] = coefficient(&ws.f);
            }
            if !has_structure(&ws.f) {
                empty[k] = true; // no vector
                continue;
            }
            if self.scaled {
                if is_stripe(&ws.f, n) {
                    empty[k] = true;
                    continue;
                }
                scale(&mut ws.f);
            }
            self.forward.process_with_scratch(&mut ws.f, &mut ws.scratch);
            transpose(&ws.f, &mut ws.t, n);
            self.forward.process_with_scratch(&mut ws.t, &mut ws.scratch);
            // conj(A) * B from the combined spectrum; second pair: times i
            for y in 0..n {
                let my = (n - y) % n;
                for x in 0..n {
                    let z = ws.t[x + y * n];
                    let m = ws.t[(n - x) % n + my * n].conj();
                    let (p, q) = (z + m, z - m); // 2 A, 2i B
                    let r = p.conj() * q; // 4i conj(A) B
                    let s = &mut ws.s[x + y * n];
                    if k == 0 {
                        s.re += r.im;
                        s.im -= r.re;
                    } else {
                        *s += r;
                    }
                }
            }
        }
        self.inverse.process_with_scratch(&mut ws.s, &mut ws.scratch);
        transpose(&ws.s, &mut ws.t, n);
        self.inverse.process_with_scratch(&mut ws.t, &mut ws.scratch);
        let half = n / 2;
        for k in (0..at.len()).filter(|&k| !empty[k]) {
            for x in 0..n {
                let from = &ws.t[(x + half) % n * n..][..n];
                let to = &mut ws.plane[x * n..(x + 1) * n];
                for (part, source) in [(0, half), (half, 0)] {
                    let (t, f) = (&mut to[part..part + half], &from[source..source + half]);
                    if k == 0 {
                        for (t, f) in t.iter_mut().zip(f) { *t = f.re }
                    } else {
                        for (t, f) in t.iter_mut().zip(f) { *t = f.im }
                    }
                }
            }
            found(k, &ws.plane, &mut ws.limited);
        }
    }
}

impl Correlator<'_> {
    fn peaks(&self, plane: &[f32], limited: &mut [f32], out: &mut Vector) {
        let n = self.planes.ia;
        out[..4].fill(f32::NAN);
        let source: &[f32] = match self.weight {
            Some(w) => {
                let mean = plane.iter().map(|&v| v as f64).sum::<f64>() as f32 / (n * n) as f32;
                for ((l, &p), &w) in limited.iter_mut().zip(plane).zip(w) {
                    *l = p * w + mean * (1.0 - w);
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
        let (px, py, sigma) = fit(n, i, |i| scaled(source[i]));
        (out[0], out[1]) = (px, py);
        if !self.last {
            return;
        }
        // second peak: remove the first one, search again (without the limited search area)
        let sigma = if sigma.is_finite() && sigma > 0.0 { sigma } else { (n / 2 - 1) as f32 / 3.0 };
        let (lo, hi) = if self.weight.is_some() { range(plane) } else { (lo, hi) };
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
            let (px, py, _) = fit(n, best.1 + at * n, |i| scaled(plane[i]));
            (out[2], out[3]) = (px, py);
        }
    }
}

/// Gauss fit through 3 points in x and y. Peaks at the edge of the matrix: NaN
fn fit(n: usize, i: usize, value: impl Fn(usize) -> f32) -> (f32, f32, f32) {
    let (y, x) = (i % n, i / n);
    if y == 0 || x == 0 || y == n - 1 || x == n - 1 {
        return (f32::NAN, f32::NAN, f32::NAN);
    }
    let centre = (n / 2) as f32;
    let f0 = value(i).ln();
    let one = |p: usize, a: f32, b: f32| {
        let (f1, f2) = (a.ln(), b.ln());
        let c = 2.0 * f1 - 4.0 * f0 + 2.0 * f2;
        let d = p as f32 + (f1 - f2) / c - centre;
        (if d > n as f32 / 2.0 { f32::NAN } else { d }, c)
    };
    let (dy, c) = one(y, value(i - 1), value(i + 1));
    let (dx, _) = one(x, value(i - n), value(i + n));
    (dx, dy, (-2.0 / c).max(0.0).sqrt())
}

fn coefficient(f: &[Complex32]) -> f32 {
    let n = f.len() as f32;
    let sum: Complex32 = f.chunks_exact(8).fold([Complex32::default(); 8], |mut s, c| {
        for i in 0..8 { s[i] += c[i] }
        s
    }).iter().sum();
    let (ma, mb) = (sum.re / n, sum.im / n);
    let (mut ab, mut aa, mut bb) = ([0.0f32; 8], [0.0f32; 8], [0.0f32; 8]);
    for c in f.chunks_exact(8) {
        for i in 0..8 {
            let (a, b) = (c[i].re - ma, c[i].im - mb);
            ab[i] += a * b;
            aa[i] += a * a;
            bb[i] += b * b;
        }
    }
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

/// Subtract the mean and divide by the standard deviation, for both windows (real and imaginary part)
fn scale(f: &mut [Complex32]) {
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
}

/// piv.clear_constant_windows: is there more than one grey value in both windows?
fn has_structure(f: &[Complex32]) -> bool {
    let (mut lo, mut hi) = ([f32::INFINITY; 16], [f32::NEG_INFINITY; 16]);
    for c in f.chunks_exact(8) {
        for i in 0..8 {
            for (k, v) in [(2 * i, c[i].re), (2 * i + 1, c[i].im)] {
                lo[k] = if v < lo[k] { v } else { lo[k] };
                hi[k] = if v > hi[k] { v } else { hi[k] };
            }
        }
    }
    (0..2).all(|p| {
        let l = lo.iter().skip(p).step_by(2).copied().fold(f32::INFINITY, f32::min);
        let h = hi.iter().skip(p).step_by(2).copied().fold(f32::NEG_INFINITY, f32::max);
        h - l > 1e-6 * h.abs().max(l.abs())
    })
}

/// piv.piv_FFTmulti. gpu: graphics card, None = processor
pub fn analyse(image1: &Grid, image2: &Grid, set: &Settings, mut gpu: Option<&mut Gpu>) -> Output {
    let passes = set.windows.len();
    let pad = set.windows[0].div_ceil(2);
    let (low, _) = range(&image1.d);
    let a = add_margin(image1, pad, low);
    let b = add_margin(image2, pad, low);
    if let Some(g) = gpu.as_deref_mut() {
        g.load(&a, &b);
    }
    let mut planner = FftPlanner::new();
    let mut old: Option<Layout> = None;
    let (mut u, mut v) = (Grid::default(), Grid::default());
    let mut result = None;
    let mut no_vectors = false; // e.g. black images: nothing to start the next pass with, all results are NaN
    for pass in 0..passes {
        let last = pass + 1 == passes;
        let ia = set.windows[pass];
        let l = layout(ia, if pass == 0 { set.step } else { ia / 2 }, a.h, a.w, pad);
        let deformed;
        let (second, y0, x0) = if let Some(o) = &old {
            vectors::validate(&mut u, &mut v);
            no_vectors |= u.d.iter().all(|a| a.is_nan());
            let s = if last { None } else { Some(4.0) };
            // vector positions of the new grid, in units of the old grid
            let position = |n: usize, new0: usize, old0: usize| -> Vec<f64> {
                (0..n).map(|i| ((new0 + i * l.step + ia / 2) as f64 - (old0 + o.ia / 2) as f64) / o.step as f64).collect()
            };
            let (qy, qx) = (position(l.ny, l.y0, o.y0), position(l.nx, l.x0, o.x0));
            let next = |g: &Grid| vectors::refine(&vectors::smooth(&vectors::inpaint(g, 4), s), &qy, &qx);
            (u, v) = rayon::join(|| next(&u), || next(&v));
            if gpu.is_some() || no_vectors {
                (&b, 0, 0) // the graphics card does the deformation
            } else {
            let big = if last && set.spline_last { Some(enlarge(&b)) } else { None };
            deformed = deform(&b, big.as_ref(), &l, &u, &v);
            (&deformed, 0, 0)
            }
        } else {
            u = Grid::new(l.ny, l.nx);
            v = Grid::new(l.ny, l.nx);
            (&b, l.y0, l.x0)
        };
        let weight = if pass > 0 { disk_weight(ia) } else { None };
        let found: Vec<Vector> = if no_vectors {
            vec![[f32::NAN; 5]; l.ny * l.nx]
        } else if let Some(g) = gpu.as_deref_mut() {
            let shift = if pass > 0 { Some((&u, &v)) } else { None };
            g.pass(&l, (a.h, a.w), shift, last && set.spline_last, weight.as_deref(), last)
        } else {
        let correlator = Correlator {
            planes: Planes { ia, scaled: false, forward: planner.plan_fft_forward(ia), inverse: planner.plan_fft_inverse(ia) },
            weight: weight.as_deref(),
            last,
            first: pass == 0,
        };
        let mut found: Vec<Vector> = vec![[f32::NAN; 5]; l.ny * l.nx];
        found.par_chunks_mut(2).enumerate().with_min_len(16).for_each_init(
            || correlator.planes.workspace(),
            |ws, (pair, out)| {
                let mut at = [(0, 0); 2];
                for (k, p) in at[..out.len()].iter_mut().enumerate() {
                    let (iy, ix) = ((2 * pair + k) % l.ny, (2 * pair + k) / l.ny);
                    *p = (l.y0 + iy * l.step + (l.x0 + ix * l.step) * a.h, y0 + iy * l.step + (x0 + ix * l.step) * second.h);
                }
                let n = out.len();
                let mut coefficients = [f32::NAN; 2];
                correlator.planes.two_windows(&a, second, &at[..n], ws, if last { Some(&mut coefficients) } else { None },
                    |k, plane, limited| correlator.peaks(plane, limited, &mut out[k]));
                for (o, c) in out.iter_mut().zip(coefficients) {
                    o[4] = c;
                }
            },
        );
        found
        };
        if last {
            let field = |k: usize, add: Option<&Grid>| Grid {
                h: l.ny,
                w: l.nx,
                d: found.iter().enumerate().map(|(i, f)| f[k] + add.map_or(0.0, |g| g.d[i])).collect(),
            };
            let (mut x, mut y) = (Grid::new(l.ny, l.nx), Grid::new(l.ny, l.nx));
            for i in 0..l.ny * l.nx {
                y.d[i] = (l.y0 + 1 - pad + ia / 2 + i % l.ny * l.step) as f32;
                x.d[i] = (l.x0 + 1 - pad + ia / 2 + i / l.ny * l.step) as f32;
            }
            result = Some(Output {
                x, y,
                u: field(0, Some(&u)), v: field(1, Some(&v)),
                corr: field(4, None),
                u2: field(2, Some(&u)), v2: field(3, Some(&v)),
            });
        } else {
            for (i, f) in found.iter().enumerate() {
                u.d[i] += f[0];
                v.d[i] += f[1];
            }
        }
        old = Some(l);
    }
    result.unwrap()
}
