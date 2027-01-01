//! piv.piv_FFTlsm: FFT passes, then adaptive least squares matching. Same steps and names as in the MATLAB file,
//! where the method is explained. Positions are pixels, 0 = centre of the first pixel (MATLAB: 1).
use crate::gpu::{memory_needed, Card, Images, Matching};
use crate::grid::{Grid, Picture, Values};
use crate::piv::{centre_weight, cubic, cubic_at, disk, enlarge, range, Layout, Planes, MARGIN};
use crate::vectors;
use rayon::prelude::*;
use rustfft::FftPlanner;

pub struct Settings {
    /// window size of every pass (even numbers)
    pub windows: Vec<usize>,
    /// step of the first pass (later passes: half of the window)
    pub step: usize,
    /// suppress the autocorrelation peak in the first pass
    pub mask_auto: bool,
    pub matching_passes: usize,
    /// see piv::Settings
    pub parts: bool,
}

pub const LAYERS: usize = 10;
pub struct Output {
    /// x, y, u, v, typevector, correlation coefficient, u2, v2, expected error, window size
    pub layers: [Grid; LAYERS],
    /// vectors that were discarded after the first pass [%]
    pub discarded: f32,
}

/// First pixel of the first window, number of windows
fn window_starts(len: usize, ia: usize, step: usize) -> (usize, usize) {
    let end = (step * (len / step) + 1 - ia) as isize; // maxi in the MATLAB file
    let n = (end - 1) as usize / step + 1;
    let rest = len as isize - end - 1 - 2 * ia.div_ceil(2) as isize;
    ((rest.max(0) as usize).div_ceil(2), n)
}

/// Size of the vector grid
pub fn vector_grid(h: usize, w: usize, set: &Settings) -> (usize, usize) {
    let last = set.windows.len() - 1;
    let ia = set.windows[last];
    let step = if last == 0 { set.step } else { ia / 2 };
    (window_starts(h, ia, step).1, window_starts(w, ia, step).1)
}

/// Positions of the vectors: first + i * step
#[derive(Clone, Copy)]
pub struct Axis {
    pub first: f64,
    pub step: usize,
    pub n: usize,
}

impl Axis {
    fn at(&self, i: usize) -> f64 {
        self.first + (i * self.step) as f64
    }
}

/// card: graphics card, None = everything on the processor. Errors come only from the graphics card
pub fn analyse(image1: &Grid, image2: &Grid, masked: Option<&[bool]>, set: &Settings, card: Option<&mut Card>) -> Result<Output, String> {
    let [image1, image2] = [image1, image2].map(|g| Picture { h: g.h, w: g.w, values: Values::Single(&g.d) });
    analyse_pictures(&image1, &image2, masked, set, card)
}

pub fn analyse_pictures(image1: &Picture, image2: &Picture, masked: Option<&[bool]>, set: &Settings, mut card: Option<&mut Card>) -> Result<Output, String> {
    let (h, w) = (image1.h, image1.w);
    let smallest = *set.windows.iter().min().unwrap();
    let constant = constant_areas(image1, smallest) || constant_areas(image2, smallest);
    // the graphics card converts 8 and 16 bit images itself
    let small = image1.small() && image2.small();
    let needed = !small || card.as_deref().is_none_or(|c| !set.windows.iter().all(|&ia| c.supports(ia)));
    let [grid1, grid2] = [image1, image2].map(|image| if needed { image.grid() } else { Grid::default() });
    let images = if small { Images::Small { images: [image1, image2], pad: 0, low: 0.0 } } else { Images::Grids([&grid1, &grid2]) };
    let (image1, image2) = (&grid1, &grid2);
    let parts = card.as_deref().is_some_and(|c| c.in_parts((h, w), memory_needed(h, w), set.parts));
    // for the last FFT pass and the matching
    let mut big = Grid::default();
    if let Some(card) = card.as_deref_mut().filter(|_| !parts) {
        card.load(&images, true, memory_needed(h, w))?;
    }
    if card.as_ref().is_none_or(|c| set.windows.len() > 1 && !c.supports(*set.windows.last().unwrap())) {
        big = enlarge(image2);
    }
    let mut planner = FftPlanner::new();
    let (mut u, mut v) = (Grid::default(), Grid::default());
    let (mut u2, mut v2) = (Grid::default(), Grid::default());
    let nothing = Axis { first: 0.0, step: 1, n: 0 };
    let (mut ay, mut ax) = (nothing, nothing); // vector positions of the FFT passes
    let mut discarded = 0.0;
    let mut out: Vec<bool> = Vec::new(); // masked vectors

    // FFT passes
    for (p, &ia) in set.windows.iter().enumerate() {
        let last = p + 1 == set.windows.len();
        let step = if p == 0 { set.step } else { ia / 2 };
        let ((y0, ny), (x0, nx)) = (window_starts(h, ia, step), window_starts(w, ia, step));
        let half = ia as f64 / 2.0 - 0.5;
        let (new_y, new_x) = (Axis { first: y0 as f64 + half, step, n: ny }, Axis { first: x0 as f64 + half, step, n: nx });
        let mut on_card = card.as_deref_mut().filter(|c| c.supports(ia));
        let mut field = None;
        let deformed;
        let (second, by, bx) = if p == 0 {
            u = Grid::new(ny, nx);
            v = Grid::new(ny, nx);
            (image2, y0, x0)
        } else {
            let lost = clean_vectors(&mut u, &mut v);
            if p == 1 {
                discarded = lost;
            }
            u = light_smoothing(&u);
            v = light_smoothing(&v);
            let f = DenseField::new(&u, &v, ay, ax, y0, (ny - 1) * step + ia);
            deformed = if on_card.is_some() { Grid::default() } else {
                deform(image2, if last { Some(&big) } else { None }, &f, x0, (nx - 1) * step + ia)
            };
            field = Some(f);
            (u, v) = rayon::join(|| to_new_grid(&u, ay, ax, new_y, new_x), || to_new_grid(&v, ay, ax, new_y, new_x));
            (&deformed, 0, 0)
        };
        (ay, ax) = (new_y, new_x);
        let planes = Planes::new(&mut planner, ia, false);
        let search = Search { ia, weight: correlation_weight(ia, p == 0, set.mask_auto), first: p == 0, last };
        let mut found = vec![[f32::NAN; 4]; ny * nx];
        if let Some(card) = on_card.as_deref_mut() {
            found = card.fft_pass(&Layout { ia, step, ny, nx, y0, x0 }, field.as_ref(), search.weight.as_deref(), last, &images, parts)?;
        } else {
        found.par_chunks_mut(2).enumerate().with_min_len(16).for_each_init(
            || planes.workspace(),
            |ws, (pair, result)| {
                let mut at = [(0, 0); 2];
                for (k, o) in at[..result.len()].iter_mut().enumerate() {
                    let (iy, ix) = ((2 * pair + k) % ny, (2 * pair + k) / ny);
                    *o = (y0 + iy * step + (x0 + ix * step) * h, by + iy * step + (bx + ix * step) * second.h);
                }
                planes.two_windows(image1, second, &at[..result.len()], ws, None,
                    |k, plane, buffer, _| result[k] = search.peaks(plane, buffer));
            },
        );
        }
        if last {
            let field = |k: usize, g: &Grid| Grid { h: ny, w: nx, d: found.iter().zip(&g.d).map(|(f, a)| f[k] + a).collect() };
            u2 = field(2, &u);
            v2 = field(3, &v);
        }
        out = vec![false; ny * nx];
        for i in 0..ny * nx {
            if let Some(m) = masked {
                let y = (ay.at(i % ny) as usize + 1).min(h - 1);
                let x = (ax.at(i / ny) as usize + 1).min(w - 1);
                out[i] = m[y + x * h];
            }
            (u.d[i], v.d[i]) = if out[i] { (f32::NAN, f32::NAN) } else { (u.d[i] + found[i][0], v.d[i] + found[i][1]) };
        }
    }

    // least squares matching
    let ia = *set.windows.last().unwrap();
    let step = ax.step;
    let (yr, xr) = (Axis { first: ay.first + 0.5, ..ay }, Axis { first: ax.first + 0.5, ..ax });
    let (fft_u, fft_v) = (u.clone(), v.clone()); // for vectors that cannot be matched
    let mut sizes: Vec<usize> = [0.75, 1.0, 1.5].iter().map(|f| (2 * (f * ia as f64 / 2.0).round() as usize).max(16)).collect();
    sizes.dedup();
    clean_vectors(&mut u, &mut v);
    (u, v) = rayon::join(|| to_new_grid(&u, ay, ax, yr, xr), || to_new_grid(&v, ay, ax, yr, xr));
    let light = ia.max(32); // window for the correction of uneven light
    let valid = masked.filter(|m| m.contains(&true));
    // large windows: sums of 2 x 2 pixels are exact enough and much faster
    let windows: Vec<(usize, Vec<Weights>, Vec<Weights>)> = sizes.iter().map(|&s| {
        let bin = if s >= 48 { 2 } else { 1 };
        (bin, weights(yr, s, h.div_ceil(bin), bin), weights(xr, s, w.div_ceil(bin), bin))
    }).collect();
    let mut a = Grid::default();
    let matching = Matching { light, constant, masked: valid, windows: &windows, yr, xr };
    if let Some(card) = card.as_deref_mut() {
        if !parts {
            card.start_matching(&matching, None);
        }
    } else {
        a = local_norm(image1, light, constant);
    }
    let mut result = Matched::default();
    for p in 0..set.matching_passes {
        if p > 0 {
            clean_vectors(&mut u, &mut v);
        }
        let field = DenseField::new(&u, &v, yr, xr, 0, h);
        let matches = if let Some(card) = card.as_deref_mut() {
            card.matching(&field, &matching, &images, parts)?
        } else {
            let b = local_norm(&deform(image2, Some(&big), &field, 0, w), light, constant);
            match_windows(&a, &b, valid, yr, xr, &windows, p + 1 == set.matching_passes)
        };
        result = best_windows(&matches, &u, &v, &sizes, step);
        u = std::mem::take(&mut result.u);
        v = std::mem::take(&mut result.v);
    }

    // output
    let (ny, nx) = (yr.n, xr.n);
    let (mut x, mut y, mut kind) = (Grid::new(ny, nx), Grid::new(ny, nx), Grid::new(ny, nx));
    for i in 0..ny * nx {
        x.d[i] = (xr.at(i / ny) + 1.0) as f32;
        y.d[i] = (yr.at(i % ny) + 1.0) as f32;
        kind.d[i] = 1.0;
        // the images do not fit to each other: keep the result of the FFT passes
        if result.window.d[i] == 0.0 || !(result.corr.d[i] > 0.1) {
            result.window.d[i] = 0.0;
            result.error.d[i] = f32::NAN;
            u.d[i] = fft_u.d[i];
            v.d[i] = fft_v.d[i];
        }
        if out[i] {
            for g in [&mut u, &mut v, &mut u2, &mut v2, &mut result.error] {
                g.d[i] = f32::NAN;
            }
            for g in [&mut kind, &mut result.corr, &mut result.window] {
                g.d[i] = 0.0;
            }
        }
    }
    Ok(Output { layers: [x, y, u, v, kind, result.corr, u2, v2, result.error, result.window], discarded })
}

/// piv.constant_areas: can a window contain only one grey value?
fn constant_areas(img: &Picture, ia: usize) -> bool {
    let (h, w) = (img.h, img.w);
    match img.values {
        Values::U8(d) => constant_blocks(d, h, w, ia),
        Values::U16(d) => constant_blocks(d, h, w, ia),
        Values::Single(d) => constant_blocks(d, h, w, ia),
        Values::Double(_) => constant_blocks(&img.grid().d, h, w, ia),
    }
}

fn constant_blocks<T: Copy + PartialEq + Sync>(d: &[T], h: usize, w: usize, ia: usize) -> bool {
    let n = ia.div_ceil(2).max(1);
    (0..w / n).into_par_iter().any(|bx| {
        (0..h / n).any(|by| {
            let first = d[by * n + bx * n * h];
            (0..n).all(|x| d[(bx * n + x) * h + by * n..][..n].iter().all(|&v| v == first))
        })
    })
}

// ------------------------------------------------------------------------------------------------
// FFT passes

/// piv.correlation_weight, displacement 0 in the centre
fn correlation_weight(ia: usize, first: bool, mask_auto: bool) -> Option<Vec<f32>> {
    if !first {
        return if ia / 3 < 3 { None } else { Some(disk(ia, if mask_auto { 4 } else { ia / 3 })) };
    }
    if mask_auto { Some(centre_weight(ia)) } else { None }
}

struct Search {
    ia: usize,
    weight: Option<Vec<f32>>,
    first: bool,
    last: bool,
}

struct Peak {
    dx: f32,
    dy: f32,
    index: usize,
    /// sigma^2
    width: f32,
}

/// Position of the largest value (the first one)
fn highest(a: &[f32]) -> usize {
    let (_, top) = range(a);
    a.iter().position(|&v| v == top).unwrap_or(0)
}

impl Search {
    /// First and second peak: displacement x, y, x, y
    fn peaks(&self, plane: &[f32], buffer: &mut [f32]) -> [f32; 4] {
        let n = self.ia;
        let (lowest, _) = range(plane);
        let one = match &self.weight {
            Some(w) => {
                let mean = plane.iter().map(|&v| v as f64).sum::<f64>() as f32 / (n * n) as f32;
                let base = if self.first { lowest } else { mean };
                for ((s, &c), &w) in buffer.iter_mut().zip(plane).zip(w) {
                    *s = base + (c - base) * w;
                }
                let (low, _) = range(buffer);
                self.fit(highest(buffer), |i| buffer[i] - low)
            }
            None => self.fit(highest(plane), |i| plane[i] - lowest),
        };
        if !self.last {
            return [one.dx, one.dy, 0.0, 0.0];
        }
        // remove the first peak, then search again
        let value = |i: usize| (plane[i] - lowest) * if self.first { self.weight.as_ref().map_or(1.0, |w| w[i]) } else { 1.0 };
        let gauss = |k: usize| (0..n).map(|i| (-(i as f32 - k as f32).powi(2) / (2.0 * one.width)).exp()).collect::<Vec<f32>>();
        let (gy, gx) = (gauss(one.index % n), gauss(one.index / n));
        buffer.fill(0.0);
        for x in 1..n - 1 {
            for y in 1..n - 1 {
                buffer[y + x * n] = value(y + x * n) * (1.0 - gx[x] * gy[y]);
            }
        }
        let i = highest(buffer);
        let two = if buffer[i] > 0.0 { self.fit(i, value) } else { Peak { dx: f32::NAN, dy: f32::NAN, index: 0, width: 0.0 } };
        [one.dx, one.dy, two.dx, two.dy]
    }

    /// 3-point Gauss fit, the correlation matrix is periodic
    fn fit(&self, index: usize, value: impl Fn(usize) -> f32) -> Peak {
        let n = self.ia;
        let (y, x) = (index % n, index / n);
        let f = |y: usize, x: usize| value(y % n + x % n * n).ln();
        let f0 = f(y, x);
        let (f1, f2, f3, f4) = (f(y + n - 1, x), f(y + 1, x), f(y, x + n - 1), f(y, x + 1));
        let (cy, cx) = (2.0 * f1 - 4.0 * f0 + 2.0 * f2, 2.0 * f3 - 4.0 * f0 + 2.0 * f4);
        let centre = (n / 2) as f32;
        let (mut dy, mut dx) = ((f1 - f2) / cy + y as f32 - centre, (f3 - f4) / cx + x as f32 - centre);
        let limit = n as f32 / 2.0 - 1.0;
        if !(dx.abs() < limit && dy.abs() < limit) || !(value(index) > 0.0) {
            (dx, dy) = (f32::NAN, f32::NAN);
        }
        let mut width = -2.0 / cy;
        let largest = (n as f32 / 6.0).powi(2);
        if !(width > 0.0 && width < largest) {
            width = largest;
        }
        Peak { dx, dy, index, width }
    }
}

/// Validation between the passes. Returns how many vectors were discarded [%]
fn clean_vectors(u: &mut Grid, v: &mut Grid) -> f32 {
    let known = u.d.iter().filter(|a| !a.is_nan()).count();
    let mut lost = 0;
    if known > 0 {
        let (u0, v0) = (u.clone(), v.clone());
        vectors::validate(u, v);
        let (h, w) = (u.h as isize, u.w as isize);
        for i in 0..u0.d.len() {
            if !u.d[i].is_nan() || u0.d[i].is_nan() {
                continue;
            }
            // a vector stays if two of its eight neighbours are almost the same
            let (y, x) = (i as isize % h, i as isize / h);
            let mut agree = 0;
            for (dy, dx) in [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)] {
                let (r, c) = (y + dy, x + dx);
                if r >= 0 && c >= 0 && r < h && c < w {
                    let k = (r + c * h) as usize;
                    agree += ((u0.d[i] - u0.d[k]).hypot(v0.d[i] - v0.d[k]) < 0.5) as usize;
                }
            }
            if agree >= 2 {
                u.d[i] = u0.d[i];
                v.d[i] = v0.d[i];
            }
        }
        for i in 0..u0.d.len() {
            if u.d[i].is_nan() || v.d[i].is_nan() {
                u.d[i] = f32::NAN;
                v.d[i] = f32::NAN;
                lost += !u0.d[i].is_nan() as usize;
            }
        }
    }
    if u.d.iter().all(|a| a.is_nan()) {
        u.d.fill(0.0);
        v.d.fill(0.0);
    } else {
        let (a, b) = rayon::join(|| vectors::inpaint(u, 4), || vectors::inpaint(v, 4));
        (*u, *v) = (a, b);
    }
    100.0 * lost as f32 / known.max(1) as f32
}

fn light_smoothing(g: &Grid) -> Grid {
    filter(g, &[0.25, 0.5, 0.25])
}

/// Filter in both directions with a symmetric kernel (sum 1), values at the edge are repeated
fn filter(g: &Grid, kernel: &[f64]) -> Grid {
    let r = (kernel.len() / 2) as isize;
    let clamp = |i: isize, n: usize| i.clamp(0, n as isize - 1) as usize;
    let mut out = Grid::new(g.h, g.w);
    out.d.par_chunks_mut(g.h).enumerate().with_min_len(16).for_each_init(|| vec![0.0f64; g.h], |c, (x, out)| {
        c.fill(0.0);
        for (k, f) in kernel.iter().enumerate() {
            let source = g.col(clamp(x as isize + k as isize - r, g.w));
            for (a, b) in c.iter_mut().zip(source) {
                *a += f * *b as f64;
            }
        }
        for (y, o) in out.iter_mut().enumerate() {
            let s: f64 = kernel.iter().enumerate().map(|(k, f)| f * c[clamp(y as isize + k as isize - r, g.h)]).sum();
            *o = s as f32;
        }
    });
    out
}

fn to_new_grid(g: &Grid, ay: Axis, ax: Axis, new_y: Axis, new_x: Axis) -> Grid {
    if g.h > 1 && g.w > 1 {
        let positions = |old: Axis, new: Axis| -> Vec<f64> { (0..new.n).map(|i| (new.at(i) - old.first) / old.step as f64).collect() };
        vectors::refine(g, &positions(ay, new_y), &positions(ax, new_x))
    } else {
        // only one row or column of vectors
        let mean = g.d.iter().sum::<f32>() / g.d.len() as f32;
        Grid { h: new_y.n, w: new_x.n, d: vec![mean; new_y.n * new_x.n] }
    }
}

/// Displacement of every pixel, outside of the vector grid as at its edge
pub struct DenseField {
    /// vectors with one more row and column at every side
    pub u: Grid,
    pub v: Grid,
    ax: Axis,
    linear: bool,
    pub y0: usize,
    /// for every pixel row: first of 4 vectors and their weights
    pub rows: Vec<(usize, [f32; 4])>,
}

impl DenseField {
    fn new(u: &Grid, v: &Grid, ay: Axis, ax: Axis, y0: usize, h: usize) -> Self {
        let linear = u.w < 4 || u.h < 4;
        let pad = |g: &Grid| {
            let mut p = Grid::new(g.h + 2, g.w + 2);
            let n = p.h;
            for x in 0..g.w {
                p.d[(x + 1) * n + 1..(x + 2) * n - 1].copy_from_slice(g.col(x));
            }
            if !linear {
                // cubic convolution: continue with the same curvature
                let next = |a: f32, b: f32, c: f32| 3.0 * a - 3.0 * b + c;
                for x in 1..p.w - 1 {
                    let o = x * n;
                    p.d[o] = next(p.d[o + 1], p.d[o + 2], p.d[o + 3]);
                    p.d[o + n - 1] = next(p.d[o + n - 2], p.d[o + n - 3], p.d[o + n - 4]);
                }
                let e = (p.w - 1) * n;
                for y in 0..n {
                    p.d[y] = next(p.d[y + n], p.d[y + 2 * n], p.d[y + 3 * n]);
                    p.d[y + e] = next(p.d[y + e - n], p.d[y + e - 2 * n], p.d[y + e - 3 * n]);
                }
            }
            p
        };
        let rows = (0..h).map(|y| node(ay, (y0 + y) as f64, linear)).collect();
        DenseField { u: pad(u), v: pad(v), ax, linear, y0, rows }
    }

    /// The same as rows, for the pixel column x
    pub fn column_node(&self, x: usize) -> (usize, [f32; 4]) {
        node(self.ax, x as f64, self.linear)
    }

    /// Displacement in the pixel column x
    fn column(&self, x: usize, du: &mut [f32], dv: &mut [f32], t: &mut Vec<f32>) {
        let (first, f) = self.column_node(x);
        for (g, out) in [(&self.u, du), (&self.v, dv)] {
            t.clear();
            t.resize(g.h + 1, 0.0); // with only one vector: 3 values + 1
            for (k, f) in f.iter().enumerate().filter(|(_, f)| **f != 0.0) {
                for (a, b) in t.iter_mut().zip(g.col(first + k)) {
                    *a += f * b;
                }
            }
            for (o, (i, f)) in out.iter_mut().zip(&self.rows) {
                let s: &[f32; 4] = t[*i..i + 4].try_into().unwrap();
                *o = f[0] * s[0] + f[1] * s[1] + f[2] * s[2] + f[3] * s[3];
            }
        }
    }
}

/// First of the 4 vectors around a position (in the enlarged grid) and their weights
fn node(axis: Axis, position: f64, linear: bool) -> (usize, [f32; 4]) {
    if axis.n == 1 {
        return (0, [0.0, 1.0, 0.0, 0.0]);
    }
    let q = ((position - axis.first) / axis.step as f64).clamp(0.0, (axis.n - 1) as f64);
    let i = (q as usize).min(axis.n - 2);
    let t = (q - i as f64) as f32;
    (i, if linear { [0.0, 1.0 - t, t, 0.0] } else { cubic(t) })
}

/// Image 2 at the pixels y0.., x0.. moved by the displacement. big: enlarged image (accurate), None: linear, 0 outside
fn deform(img: &Grid, big: Option<&Grid>, field: &DenseField, x0: usize, w: usize) -> Grid {
    let h = field.rows.len();
    let (ih, iw) = (img.h, img.w);
    let mut out = Grid::new(h, w);
    out.d.par_chunks_mut(h).enumerate().for_each_init(
        || (vec![0.0f32; h], vec![0.0f32; h], Vec::new()),
        |(du, dv, t), (x, col)| {
            field.column(x0 + x, du, dv, t);
            let px = (x0 + x) as f32;
            if let Some(big) = big {
                let (bh, m) = (big.h, MARGIN as f32);
                for y in 0..h {
                    let qx = 2.0 * ((px + du[y]).max(0.0).min((iw - 1) as f32) + m);
                    let qy = 2.0 * (((field.y0 + y) as f32 + dv[y]).max(0.0).min((ih - 1) as f32) + m);
                    let (bx, by) = (qx as i32, qy as i32);
                    let (cx, cy) = (cubic(qx - bx as f32), cubic(qy - by as f32));
                    let o = (by as usize - 1) + (bx as usize - 1) * bh;
                    col[y] = cubic_at(&big.d, o, bh, cx, cy);
                }
            } else {
                for y in 0..h {
                    let (qx, qy) = (px + du[y], (field.y0 + y) as f32 + dv[y]);
                    if !(qx >= 0.0 && qy >= 0.0 && qx <= (iw - 1) as f32 && qy <= (ih - 1) as f32) {
                        continue; // outside of the image: 0
                    }
                    let (bx, by) = ((qx as usize).min(iw - 2), (qy as usize).min(ih - 2));
                    let (tx, ty) = (qx - bx as f32, qy - by as f32);
                    let p = &img.d[by + bx * ih..by + bx * ih + ih + 2];
                    let a = p[0] + (p[1] - p[0]) * ty;
                    let b = p[ih] + (p[ih + 1] - p[ih]) * ty;
                    col[y] = a + (b - a) * tx;
                }
            }
        },
    );
    out
}

// ------------------------------------------------------------------------------------------------
// least squares matching

/// Subtract the local mean and divide by the local standard deviation (uneven light). Window n x n
fn local_norm(img: &Grid, n: usize, constant: bool) -> Grid {
    let (h, w) = (img.h, img.w);
    let (before, after) = (n - 1 - n / 2, n / 2);
    let count = |i: usize, len: usize| ((i + after).min(len - 1) - i.saturating_sub(before) + 1) as f64;
    // sums of the columns: grey value and its square
    let mut sums = vec![[0.0f32; 2]; h * w];
    sums.par_chunks_mut(h).enumerate().for_each(|(x, out)| {
        let c = img.col(x);
        let (mut s, mut q) = (0.0f64, 0.0f64);
        for &v in &c[..after.min(h)] {
            s += v as f64;
            q += v as f64 * v as f64;
        }
        for y in 0..h {
            if y + after < h {
                let v = c[y + after] as f64;
                s += v;
                q += v * v;
            }
            if y > before {
                let v = c[y - before - 1] as f64;
                s -= v;
                q -= v * v;
            }
            out[y] = [s as f32, q as f32];
        }
    });
    let ny: Vec<f64> = (0..h).map(|y| count(y, h)).collect();
    let mut out = Grid::new(h, w);
    const BLOCK: usize = 64; // columns
    out.d.par_chunks_mut(h * BLOCK).enumerate().for_each(|(b, part)| {
        let first = b * BLOCK;
        let mut acc = vec![[0.0f64; 2]; h];
        let change = |acc: &mut [[f64; 2]], x: usize, sign: f64| {
            for (a, s) in acc.iter_mut().zip(&sums[x * h..(x + 1) * h]) {
                a[0] += sign * s[0] as f64;
                a[1] += sign * s[1] as f64;
            }
        };
        for x in first.saturating_sub(before)..(first + after).min(w) {
            change(&mut acc, x, 1.0);
        }
        for (k, col) in part.chunks_exact_mut(h).enumerate() {
            let x = first + k;
            if x + after < w {
                change(&mut acc, x + after, 1.0);
            }
            if k > 0 && x > before {
                change(&mut acc, x - before - 1, -1.0);
            }
            let nx = count(x, w);
            let source = img.col(x);
            for y in 0..h {
                let f = 1.0 / (nx * ny[y]);
                let m = acc[y][0] * f;
                let s = (acc[y][1] * f - m * m).max(1e-6);
                col[y] = (source[y] - m as f32) / (s as f32).sqrt();
            }
            if constant {
                for v in col.iter_mut().filter(|v| v.abs() < 0.001) {
                    *v = 0.0; // only rounding errors
                }
            }
        }
    });
    out
}

#[derive(Default)]
struct Matched {
    u: Grid,
    v: Grid,
    corr: Grid,
    error: Grid,
    window: Grid,
}

/// Gauss weights of one window, multiplied with 1, t and t^2 (t = distance from the centre / window size)
pub struct Weights {
    pub first: usize,
    pub k: [Vec<f32>; 3], // length: multiple of 8, filled with 0
    pub sum: f32,
}

fn weights(axis: Axis, size: usize, len: usize, bin: usize) -> Vec<Weights> {
    (0..axis.n).map(|i| {
        let distance = |j: usize| (j as f64 * bin as f64 + (bin as f64 - 1.0) / 2.0 - axis.at(i)) / size as f64;
        let guess = ((axis.at(i) - 0.75 * size as f64) / bin as f64 - 2.0).max(0.0) as usize;
        let inside: Vec<usize> = (guess..len.min(guess + 2 * size)).filter(|&j| distance(j).abs() <= 0.75).collect();
        let n = inside.len().next_multiple_of(8);
        let mut k = [vec![0.0f32; n], vec![0.0f32; n], vec![0.0f32; n]];
        for (o, &j) in inside.iter().enumerate() {
            let t = distance(j);
            let g = (-8.0 * t * t).exp();
            k[0][o] = g as f32;
            k[1][o] = (g * t) as f32;
            k[2][o] = (g * t * t) as f32;
        }
        Weights { first: inside[0], sum: k[0].iter().sum(), k }
    }).collect()
}

const PRODUCTS: usize = 10;
const COMBOS: usize = 18;
/// Which product is summed with which weight in y direction. Products: Ix Ix, Ix Iy, Iy Iy, Ix D, Iy D, D D, A B, A A, B B, valid
const VERTICAL: [(usize, usize); COMBOS] = [(0, 0), (1, 0), (2, 0), (0, 1), (1, 1), (2, 1), (0, 2), (1, 2), (2, 2),
    (3, 0), (4, 0), (3, 1), (4, 1), (5, 0), (6, 0), (7, 0), (8, 0), (9, 0)];
const SUMS: usize = 29;
/// Which result of VERTICAL is summed with which weight in x direction.
/// For the 3 products of the gradients: 1, x, y, x^2, x y, y^2; for the 2 products with D: 1, x, y; then D D, A B, A A, B B, valid
const HORIZONTAL: [(usize, usize); SUMS] = [
    (0, 0), (0, 1), (3, 0), (0, 2), (3, 1), (6, 0),
    (1, 0), (1, 1), (4, 0), (1, 2), (4, 1), (7, 0),
    (2, 0), (2, 1), (5, 0), (2, 2), (5, 1), (8, 0),
    (9, 0), (9, 1), (11, 0), (10, 0), (10, 1), (12, 0),
    (13, 0), (14, 0), (15, 0), (16, 0), (17, 0)];

fn needed(product: usize, want_r: bool, mask: bool) -> bool {
    match product { 0..=5 => true, 6..=8 => want_r, _ => mask }
}

/// One pass of least squares matching: [du dv variance r] for every window size. a, b: images after local_norm
fn match_windows(a: &Grid, b: &Grid, masked: Option<&[bool]>, yr: Axis, xr: Axis, windows: &[(usize, Vec<Weights>, Vec<Weights>)], want_r: bool) -> Vec<Vec<[f32; 4]>> {
    let (h, w) = (a.h, a.w);
    let (ny, nx) = (yr.n, xr.n);
    let mask = masked.is_some();
    let mut mean = Grid::new(h, w);
    mean.d.par_chunks_mut(h).enumerate().for_each(|(x, m)| {
        for ((m, a), b) in m.iter_mut().zip(a.col(x)).zip(b.col(x)) {
            *m = (a + b) / 2.0;
        }
    });
    let bins: Vec<usize> = windows.iter().map(|w| w.0).collect();
    let mut place = Vec::new(); // where the results of every window size start in a pair of columns
    let mut length = 0;
    for bin in &bins {
        place.push(length);
        length += COMBOS * ny * (2 / bin);
    }

    // sums in y direction, for pairs of pixel columns
    let mut vertical = vec![0.0f32; w.div_ceil(2) * length];
    let tall = h + 16; // with zeros at the end
    vertical.par_chunks_mut(length).enumerate().for_each_init(
        || (vec![0.0f32; 2 * PRODUCTS * tall], vec![0.0f32; PRODUCTS * tall], [vec![0.0f32; tall], vec![0.0f32; tall], vec![0.0f32; tall]]),
        |(columns, halved, buffers), (pair, out)| {
            for c in 0..2 {
                let part = &mut columns[c * PRODUCTS * tall..(c + 1) * PRODUCTS * tall];
                if 2 * pair + c < w {
                    products(a, b, &mean, masked, 2 * pair + c, want_r, part, tall, buffers);
                } else {
                    part.fill(0.0);
                }
            }
            if bins.contains(&2) {
                let (one, two) = columns.split_at(PRODUCTS * tall);
                for p in (0..PRODUCTS).filter(|&p| needed(p, want_r, mask)) {
                    let (one, two) = (&one[p * tall..(p + 1) * tall], &two[p * tall..(p + 1) * tall]);
                    for (o, (a, b)) in halved[p * tall..].iter_mut().zip(one.chunks_exact(2).zip(two.chunks_exact(2))) {
                        *o = a[0] + a[1] + b[0] + b[1];
                    }
                }
            }
            for (k, &start) in place.iter().enumerate() {
                if bins[k] == 2 {
                    sums_of_column(halved, tall, &windows[k].1, want_r, mask, &mut out[start..start + COMBOS * ny]);
                } else {
                    for c in 0..2 {
                        let o = start + c * COMBOS * ny;
                        sums_of_column(&columns[c * PRODUCTS * tall..], tall, &windows[k].1, want_r, mask, &mut out[o..o + COMBOS * ny]);
                    }
                }
            }
        },
    );

    // sums in x direction, then solve the equations
    (0..windows.len()).map(|k| {
        let bin = bins[k];
        let mut result = vec![[0.0f32; 4]; ny * nx];
        result.par_chunks_mut(ny).enumerate().for_each_init(|| vec![0.0f32; SUMS * ny], |s, (i, result)| {
            s.fill(0.0);
            let weight = &windows[k].2[i];
            for j in 0..weight.k[0].len() {
                let column = weight.first + j;
                if weight.k[0][j] == 0.0 {
                    continue;
                }
                let o = if bin == 2 { column * length } else { column / 2 * length + column % 2 * COMBOS * ny } + place[k];
                let source = &vertical[o..o + COMBOS * ny];
                for (to, &(from, m)) in s.chunks_exact_mut(ny).zip(&HORIZONTAL) {
                    if needed(VERTICAL[from].0, want_r, mask) {
                        let f = weight.k[m][j];
                        for (a, b) in to.iter_mut().zip(&source[from * ny..(from + 1) * ny]) {
                            *a = b.mul_add(f, *a);
                        }
                    }
                }
            }
            for (y, r) in result.iter_mut().enumerate() {
                let sum: [f64; SUMS] = std::array::from_fn(|n| s[n * ny + y] as f64);
                let area = if mask { sum[28].max(1.0) } else { windows[k].1[y].sum as f64 * weight.sum as f64 * (bin * bin) as f64 };
                *r = solve(&sum, area, want_r);
            }
        });
        result
    }).collect()
}

/// Displacement from the best window size of every vector. u0, v0: displacement with which image 2 was deformed
fn best_windows(results: &[Vec<[f32; 4]>], u0: &Grid, v0: &Grid, sizes: &[usize], step: usize) -> Matched {
    let (ny, nx) = (u0.h, u0.w);
    // displacement and estimated variance of every window size
    let mut candidates: Vec<[Grid; 3]> = Vec::new();
    for (&size, r) in sizes.iter().zip(results) {
        let sigma = size as f64 / 4.0 / step as f64;
        // averaged start field + correction. Without the average, the noise of the start field would stay in the result
        let (mut u, mut v) = rayon::join(|| average(u0, sigma), || average(v0, sigma));
        let mut e = Grid::new(ny, nx);
        for (i, r) in r.iter().enumerate() {
            u.d[i] += r[0];
            v.d[i] += r[1];
            e.d[i] = if r[0].hypot(r[1]) < 1.0 { r[2] } else { f32::INFINITY }; // the matching works only for small corrections
        }
        candidates.push([u, v, e]);
    }
    let around = ((sizes[0] as f64 / step as f64).round() as usize).max(1);
    let (pick, error) = choose_window(&candidates, around, sizes[0] == 16);
    let nan = Grid { h: ny, w: nx, d: vec![f32::NAN; ny * nx] };
    let mut m = Matched { u: nan.clone(), v: nan, corr: Grid::new(ny, nx), error, window: Grid::new(ny, nx) };
    for (i, k) in pick.iter().enumerate() {
        if let Some(k) = *k {
            m.u.d[i] = candidates[k][0].d[i];
            m.v.d[i] = candidates[k][1].d[i];
            m.corr.d[i] = results[k][i][3];
            m.window.d[i] = sizes[k] as f32;
        }
    }
    m
}

/// The products that are summed in every window, for one pixel column. out: PRODUCTS columns with the length tall
fn products(a: &Grid, b: &Grid, mean: &Grid, masked: Option<&[bool]>, x: usize, want_r: bool, out: &mut [f32], tall: usize, [ix, iy, difference]: &mut [Vec<f32>; 3]) {
    const K: [f32; 3] = [45.0 / 60.0, -9.0 / 60.0, 1.0 / 60.0]; // derivative
    let (h, w) = (a.h, a.w);
    ix.fill(0.0);
    for (d, k) in K.iter().enumerate() {
        let d = d + 1;
        if x + d < w {
            for (i, m) in ix.iter_mut().zip(mean.col(x + d)) { *i += k * m }
        }
        if x >= d {
            for (i, m) in ix.iter_mut().zip(mean.col(x - d)) { *i -= k * m }
        }
    }
    let m = mean.col(x);
    let slope = |y: usize| {
        let at = |i: isize| if i >= 0 && i < h as isize { m[i as usize] } else { 0.0 };
        let y = y as isize;
        K[0] * (at(y + 1) - at(y - 1)) + K[1] * (at(y + 2) - at(y - 2)) + K[2] * (at(y + 3) - at(y - 3))
    };
    for (i, c) in iy[3..h - 3].iter_mut().zip(m.windows(7)) {
        *i = K[0] * (c[4] - c[2]) + K[1] * (c[5] - c[1]) + K[2] * (c[6] - c[0]);
    }
    for y in (0..3).chain(h - 3..h) {
        iy[y] = slope(y);
    }
    let (ca, cb, ix, iy) = (a.col(x), b.col(x), &ix[..h], &iy[..h]);
    for ((d, a), b) in difference.iter_mut().zip(ca).zip(cb) {
        *d = a - b;
    }
    let d = &difference[..h];
    let pairs = [(ix, ix), (ix, iy), (iy, iy), (ix, d), (iy, d), (d, d), (ca, cb), (ca, ca), (cb, cb)];
    for (k, (part, (p, q))) in out.chunks_exact_mut(tall).zip(pairs).enumerate() {
        if needed(k, want_r, false) {
            for ((o, p), q) in part.iter_mut().zip(p).zip(q) {
                *o = p * q;
            }
        }
    }
    if let Some(m) = masked {
        let m = &m[x * h..(x + 1) * h];
        for part in out.chunks_exact_mut(tall).take(PRODUCTS - 1) {
            for (v, &m) in part.iter_mut().zip(m) {
                if m { *v = 0.0 }
            }
        }
        for (v, &m) in out[(PRODUCTS - 1) * tall..].iter_mut().zip(m) {
            *v = !m as u8 as f32;
        }
    }
}

/// Weighted sums of one pixel column for all windows. out: COMBOS x number of windows
fn sums_of_column(data: &[f32], tall: usize, windows: &[Weights], want_r: bool, mask: bool, out: &mut [f32]) {
    let ny = windows.len();
    for (to, (product, m)) in out.chunks_exact_mut(ny).zip(VERTICAL) {
        if !needed(product, want_r, mask) {
            continue;
        }
        let column = &data[product * tall..(product + 1) * tall];
        for (o, w) in to.iter_mut().zip(windows) {
            let k = &w.k[m];
            let mut s = [0.0f32; 8];
            for (a, b) in k.chunks_exact(8).zip(column[w.first..w.first + k.len()].chunks_exact(8)) {
                for i in 0..8 {
                    s[i] = a[i].mul_add(b[i], s[i]);
                }
            }
            *o = s.iter().sum();
        }
    }
}

/// Unknown: displacement and its linear change in x and y = 6 unknowns. s: see HORIZONTAL
fn solve(s: &[f64; SUMS], area: f64, want_r: bool) -> [f32; 4] {
    let mut m = [[0.0f64; 6]; 6];
    const PLACE: [[usize; 3]; 3] = [[0, 1, 2], [1, 3, 4], [2, 4, 5]];
    for i in 0..3 {
        for j in 0..3 {
            let k = PLACE[i][j];
            m[i][j] = s[k];
            m[i][j + 3] = s[6 + k];
            m[i + 3][j] = s[6 + k];
            m[i + 3][j + 3] = s[12 + k];
        }
    }
    let r: [f64; 6] = std::array::from_fn(|i| s[18 + i]);
    // Cholesky decomposition m = l * l'
    let mut l = [[0.0f64; 6]; 6];
    for i in 0..6 {
        m[i][i] += 1e-5;
        for j in 0..=i {
            let mut t = m[i][j];
            for k in 0..j {
                t -= l[i][k] * l[j][k];
            }
            l[i][j] = if i == j { t.sqrt() } else { t / l[j][j] };
        }
    }
    let solution = |right: [f64; 6]| {
        let mut z = right;
        for i in 0..6 {
            for k in 0..i {
                z[i] -= l[i][k] * z[k];
            }
            z[i] /= l[i][i];
        }
        for i in (0..6).rev() {
            for k in i + 1..6 {
                z[i] -= l[k][i] * z[k];
            }
            z[i] /= l[i][i];
        }
        z
    };
    let z = solution(r);
    let first = solution([1.0, 0.0, 0.0, 0.0, 0.0, 0.0])[0];
    let second = solution([0.0, 0.0, 0.0, 1.0, 0.0, 0.0])[3];
    let explained: f64 = z.iter().zip(&r).map(|(a, b)| a * b).sum();
    let rest = (s[24] - explained).max(0.0) / area; // squared image difference that remains
    let corr = if want_r { s[25] / (s[26] * s[27]).sqrt() } else { 0.0 };
    [z[0] as f32, z[3] as f32, (rest * (first + second)) as f32, corr as f32]
}

/// Average with the weight of the matching window: 2 G - G*G
fn average(g: &Grid, sigma: f64) -> Grid {
    let r = (3.0 * sigma).ceil() as usize;
    let mut kernel: Vec<f64> = (0..2 * r + 1).map(|i| (-(i as f64 - r as f64).powi(2) / (2.0 * sigma * sigma)).exp()).collect();
    let sum: f64 = kernel.iter().sum();
    kernel.iter_mut().for_each(|k| *k /= sum);
    let mut one = filter(g, &kernel);
    let two = filter(&one, &kernel);
    for (a, b) in one.d.iter_mut().zip(&two.d) {
        *a = 2.0 * *a - b;
    }
    one
}

/// Which window size is best for which vector (None: no result), and its expected error
fn choose_window(candidates: &[[Grid; 3]], around: usize, very_small: bool) -> (Vec<Option<usize>>, Grid) {
    let (ny, nx) = (candidates[0][0].h, candidates[0][0].w);
    let n = ny * nx;
    let safety = 1.5f32 * 1.5; // the estimated random error is a little too small
    let error = |k: usize, i: usize| candidates[k][2].d[i] * safety * if very_small && k == 0 { 2.0 } else { 1.0 };
    // smallest window with a result
    let small: Vec<Option<usize>> = (0..n).into_par_iter().with_min_len(4096).map(|i| (0..candidates.len()).find(|&k| error(k, i).is_finite())).collect();
    let mut best = vec![(f32::INFINITY, None); n]; // expected error, number of the window size
    for (k, c) in candidates.iter().enumerate() {
        // difference to the smallest window (NaN: no result)
        let difference: Vec<f32> = small.par_iter().enumerate().with_min_len(4096).map(|(i, s)| match s {
            Some(s) if error(k, i).is_finite() => {
                let (du, dv) = (c[0].d[i] - candidates[*s][0].d[i], c[1].d[i] - candidates[*s][1].d[i]);
                du * du + dv * dv - (error(*s, i) - error(k, i)).max(0.0)
            }
            _ => f32::NAN,
        }).collect();
        let mean = local_mean(&difference, ny, nx, around);
        best.par_iter_mut().enumerate().with_min_len(4096).for_each(|(i, best)| {
            let e = mean[i].max(0.0) as f32 + error(k, i);
            if !difference[i].is_nan() && e < best.0 {
                *best = (e, Some(k));
            }
        });
    }
    let pick: Vec<Option<usize>> = best.iter().map(|b| b.1).collect();
    let d = (0..n).map(|i| match pick[i] {
        None => f32::NAN,
        Some(0) if very_small => (best[i].0 / 2.0).sqrt(), // the factor 2 is only for the choice, not for the output
        Some(_) => best[i].0.sqrt(),
    }).collect();
    (pick, Grid { h: ny, w: nx, d })
}

/// Mean over n neighbours to every side, without NaN
fn local_mean(g: &[f32], h: usize, w: usize, n: usize) -> Vec<f64> {
    let mut out = vec![0.0f64; h * w];
    out.par_chunks_mut(h).enumerate().with_min_len(16).for_each_init(|| vec![[0.0f64; 2]; h], |sums, (x, out)| {
        sums.fill([0.0; 2]);
        for k in x.saturating_sub(n)..(x + n + 1).min(w) {
            for (s, &v) in sums.iter_mut().zip(&g[k * h..(k + 1) * h]) {
                if !v.is_nan() {
                    s[0] += v as f64;
                    s[1] += 1.0;
                }
            }
        }
        for (y, o) in out.iter_mut().enumerate() {
            let s = sums[y.saturating_sub(n)..(y + n + 1).min(h)].iter().fold([0.0; 2], |a, b| [a[0] + b[0], a[1] + b[1]]);
            *o = s[0] / s[1].max(1.0);
        }
    });
    out
}
