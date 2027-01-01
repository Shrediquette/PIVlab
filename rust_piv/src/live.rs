//! Displacement of one image pair in the live preview: binning, contrast, multipass FFT, as in acquisition.realtime_calculate
use crate::gpu::Card;
use crate::grid::Grid;
use crate::piv;
use rayon::prelude::*;

/// Radius of the area for the contrast (31 x 31 pixels)
const R: usize = 15;

/// Mean of b x b pixels. Remaining rows and columns are left out
pub fn bin<T: Copy + Sync>(img: &[T], h: usize, w: usize, b: usize, value: impl Fn(T) -> f32 + Sync) -> Grid {
    let mut out = Grid::new(h / b, w / b);
    let (oh, scale) = (out.h, 1.0 / (b * b) as f32);
    out.d.par_chunks_mut(oh).enumerate().with_min_len(8).for_each(|(x, to)| {
        for column in img[x * b * h..].chunks(h).take(b) {
            for (t, p) in to.iter_mut().zip(column.chunks_exact(b)) {
                *t += p.iter().map(|&v| value(v)).sum::<f32>();
            }
        }
        to.iter_mut().for_each(|t| *t *= scale);
    });
    out
}

fn standard_deviation(a: &Grid) -> f64 {
    let n = a.d.len() as f64;
    let (s, q) = a.d.par_chunks(65536).map(|p| p.iter().fold((0.0, 0.0), |(s, q), &v| (s + v as f64, q + v as f64 * v as f64)))
        .reduce(|| (0.0, 0.0), |a, b| (a.0 + b.0, a.1 + b.1));
    ((q - s * s / n).max(0.0) / (n - 1.0).max(1.0)).sqrt()
}

/// Sums of the values and of the squares in 31 rows around every pixel. Outside of the image: value at the border.
/// The grey values are whole numbers / binning^2: the sums have no rounding errors
fn column_sums(c: &[f32], out: &mut [[f64; 2]]) {
    let h = c.len();
    let both = |v: f32| [v as f64, v as f64 * v as f64];
    let mut s = [0.0; 2];
    for k in 0..2 * R + 1 {
        let v = both(c[k.saturating_sub(R).min(h - 1)]);
        s = [s[0] + v[0], s[1] + v[1]];
    }
    for y in 0..h {
        out[y] = s;
        let (new, old) = (both(c[(y + R + 1).min(h - 1)]), both(c[y.saturating_sub(R)]));
        s = [s[0] + new[0] - old[0], s[1] + new[1] - old[1]];
    }
}

/// (image - local mean) / (local standard deviation + noise)
pub fn equalise_contrast(img: &Grid, noise: f64) -> Grid {
    const PART: usize = 96;
    let (h, w) = (img.h, img.w);
    let mut out = Grid::new(h, w);
    let n = ((2 * R + 1) * (2 * R + 1)) as f64;
    out.d.par_chunks_mut(PART * h).enumerate().for_each(|(part, out)| {
        // the sums of 31 columns, the oldest one is replaced
        let column = |x: isize| img.col(x.clamp(0, w as isize - 1) as usize);
        let first = (part * PART) as isize;
        let mut ring = vec![[0.0; 2]; (2 * R + 1) * h];
        let mut sum = vec![[0.0; 2]; h];
        for (k, r) in ring.chunks_exact_mut(h).enumerate() {
            column_sums(column(first + k as isize - R as isize), r);
            for (s, r) in sum.iter_mut().zip(r) {
                *s = [s[0] + r[0], s[1] + r[1]];
            }
        }
        let mut next = vec![[0.0; 2]; h];
        for (x, out) in out.chunks_exact_mut(h).enumerate() {
            for ((o, &v), s) in out.iter_mut().zip(img.col(first as usize + x)).zip(&sum) {
                let m = s[0] / n;
                let e = ((v as f64 - m) / ((s[1] / n - m * m).max(0.0).sqrt() + noise)).clamp(-1.0, 4.0);
                *o = if e.abs() < 0.001 { 0.0 } else { e as f32 };
            }
            column_sums(column(first + (x + R + 1) as isize), &mut next);
            let old = &mut ring[x % (2 * R + 1) * h..][..h];
            for ((s, o), n) in sum.iter_mut().zip(old).zip(&next) {
                *s = [s[0] + n[0] - o[0], s[1] + n[1] - o[1]];
                *o = *n;
            }
        }
    });
    out
}

/// true: constant grey value in the interrogation area (32 x 32 pixels) around x, y
fn no_structure(a: &Grid, x: f32, y: f32) -> bool {
    let (x, y) = ((x.round() as usize).min(a.w), (y.round() as usize).min(a.h));
    let sum: f32 = (x.saturating_sub(16)..(x + 16).min(a.w))
        .map(|c| a.col(c)[y.saturating_sub(16)..(y + 16).min(a.h)].iter().map(|v| v * v).sum::<f32>()).sum();
    sum / 1024.0 < 0.0004
}

/// a, b: images after the binning. grey: size of a grey value of an 8 bit image. windows: see piv::Settings
/// Result: x, y, u, v, correlation coefficient, 1 = no structure in the images (all in pixels of the binned image)
pub fn calculate(a: &Grid, b: &Grid, grey: f64, windows: Vec<usize>, card: Option<&mut Card>) -> Result<Vec<Grid>, String> {
    let step = windows[0] / 2;
    if a.h.min(a.w) < windows[0] + if windows.len() > 1 { step } else { 0 } {
        return Err("The images are too small.".into());
    }
    if standard_deviation(a) < 0.5 * grey || standard_deviation(b) < 0.5 * grey {
        // no particles, e.g. a dark image
        let mut r = vec![Grid::new((a.h - 16) / 16, (a.w - 16) / 16); 6];
        let h = r[0].h;
        for i in 0..r[0].d.len() {
            r[0].d[i] = (17 + 16 * (i / h)) as f32;
            r[1].d[i] = (17 + 16 * (i % h)) as f32;
            r[2].d[i] = f32::NAN;
            r[3].d[i] = f32::NAN;
            r[5].d[i] = 1.0;
        }
        return Ok(r);
    }
    let (a, b) = (equalise_contrast(a, 3.0 * grey), equalise_contrast(b, 3.0 * grey));
    let set = piv::Settings { parts: false, ..piv::Settings::new(windows, step) };
    let [x, y, u, v, _, correlation, _, _] = piv::analyse(&a, &b, None, &set, card)?.layers;
    let mut empty = Grid::new(x.h, x.w);
    for ((e, &x), &y) in empty.d.iter_mut().zip(&x.d).zip(&y.d) {
        *e = (no_structure(&a, x, y) || no_structure(&b, x, y)) as u8 as f32;
    }
    Ok(vec![x, y, u, v, correlation, empty])
}
