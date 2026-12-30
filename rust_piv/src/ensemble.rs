//! One pass of piv.piv_FFTensemble: the correlation matrices of all image pairs are added up, then the peaks are searched.
//! Everything else (images, masks, vectors between the passes) is done by MATLAB.
use crate::gpu::{memory_needed_fft, Card, Job};
use crate::grid::{Grid, Picture, Values};
use crate::piv::{deform_to, enlarge_to, fit, range, shifts, Layout, Planes};
use rayon::prelude::*;
use rustfft::FftPlanner;

pub struct Settings {
    pub layout: Layout,
    /// margin around the images
    pub pad: usize,
    /// displacement of the previous pass at every window (not in the first pass)
    pub field: Option<(Grid, Grid)>,
    /// accurate interpolation (true) or linear
    pub spline: bool,
    /// zeros around the windows
    pub linear_correlation: bool,
    /// product of the correlation matrices of 5 shifted windows
    pub repeat: bool,
}

/// Sums for every window: mean grey values (see Planes::two_windows), correlation coefficients, number of image pairs, not used
pub type Sums = [f32; 4];

pub struct Ensemble {
    set: Settings,
    planes: Planes,
    shifts: Vec<(isize, isize)>,
    pub on_card: bool,
    /// Every image pair counts with its contrast, as in MATLAB. In units of the first pair: the product of 5 matrices would
    /// be too small or too large for single precision
    reference: Option<f32>,
    /// sum of the correlation matrices of all windows, only without graphics card
    total: Vec<f32>,
    sums: Vec<Sums>,
    /// images with margin, enlarged image 2, deformed image 2. Kept, because new memory for every image pair takes time
    a: Grid,
    b: Grid,
    big: Grid,
    deformed: Vec<Grid>,
}

impl Ensemble {
    /// card: graphics card, None = processor
    pub fn new(set: Settings, card: Option<&mut Card>) -> Result<Ensemble, String> {
        let l = &set.layout;
        let (n, count) = (l.ia * l.ia, l.ny * l.nx);
        let shifts = shifts(l.step, set.repeat);
        let mut on_card = false;
        if let Some(card) = card.filter(|c| c.supports_fft(l.ia, set.linear_correlation, shifts.len())) {
            card.ensemble_start(count, n)?;
            on_card = true;
        }
        let planes = Planes::new(&mut FftPlanner::new(), l.ia, set.linear_correlation);
        let (total, sums) = if on_card { Default::default() } else { (vec![0.0; count * n], vec![[0.0; 4]; count]) };
        Ok(Ensemble { set, planes, shifts, on_card, reference: None, total, sums, a: Grid::default(), b: Grid::default(), big: Grid::default(), deformed: Vec::new() })
    }

    /// Add an image pair. valid: windows that are not masked
    pub fn add(&mut self, image1: &Picture, image2: &Picture, valid: &[bool], card: Option<&mut Card>) -> Result<(), String> {
        let (set, l, shifts) = (&self.set, &self.set.layout, &self.shifts[..]);
        let (low, contrast) = image1.statistics();
        let reference = *self.reference.get_or_insert_with(|| {
            let c = contrast * image2.statistics().1;
            if c > 0.0 && c.is_finite() { c } else { 1.0 }
        });
        let (h, w) = (image1.h + 2 * set.pad, image1.w + 2 * set.pad);
        let enlarged = set.spline && set.field.is_some();
        let small = matches!((image1.values, image2.values), (Values::U8(_) | Values::U16(_), Values::U8(_) | Values::U16(_)));
        if !(self.on_card && small) {
            for (g, image) in [(&mut self.a, image1), (&mut self.b, image2)] {
                if (g.h, g.w) != (h, w) {
                    *g = Grid::new(h, w);
                }
                g.d.par_chunks_mut(h).enumerate().with_min_len(32).for_each(|(x, c)| image.column_with_margin(x, set.pad, low, c));
            }
        }
        let (a, b) = (&self.a, &self.b);
        if self.on_card {
            let card = card.ok_or("the graphics card is missing")?;
            let needed = memory_needed_fft(h, w, set.repeat) + 4 * l.ia * l.ia * l.ny * l.nx;
            if small {
                card.load_pictures([image1, image2], set.pad, low, enlarged, needed)?;
            } else {
                card.load(a, b, enlarged, needed)?;
            }
            let valid: Vec<f32> = valid.iter().map(|&v| v as u8 as f32).collect();
            return card.ensemble_add(&Job { l, field: set.field.as_ref().map(|(u, v)| (u, v)), spline: set.spline, weight: Some(&valid), last: false,
                linear: set.linear_correlation, gauss_2d: false, shifts, ensemble: Some(reference) });
        }
        if let Some((u, v)) = &set.field {
            if enlarged {
                enlarge_to(b, &mut self.big);
            }
            self.deformed.resize_with(shifts.len(), Grid::default);
            for (g, &s) in self.deformed.iter_mut().zip(shifts) {
                deform_to(b, if enlarged { Some(&self.big) } else { None }, l, u, v, s, true, g);
            }
        }
        let deformed = &self.deformed;
        let n = l.ia * l.ia;
        let planes = &self.planes;
        self.total.par_chunks_mut(2 * n).zip(self.sums.par_chunks_mut(2)).enumerate().with_min_len(16).for_each_init(
            || (planes.workspace(), vec![0.0f32; if shifts.len() > 1 { 2 * n } else { 0 }]),
            |(ws, product), (first, (total, sums))| {
                let first = 2 * first;
                // one or two windows that are not masked
                let mut nr = [0; 2];
                let mut count = 0;
                for k in (0..sums.len()).filter(|k| valid[first + k]) {
                    nr[count] = k;
                    count += 1;
                }
                if count == 0 {
                    return;
                }
                let (mut coefficients, mut constant, mut results, mut size) = ([f32::NAN; 2], [false; 2], [0; 2], [1.0f32; 2]);
                for (s, &(dy, dx)) in shifts.iter().enumerate() {
                    let second = deformed.get(s).unwrap_or(b);
                    let mut at = [(0, 0); 2];
                    for (p, k) in at[..count].iter_mut().zip(nr) {
                        let (iy, ix) = ((first + k) % l.ny * l.step, (first + k) / l.ny * l.step);
                        let start = |h: usize| (l.y0 + iy).wrapping_add_signed(dy) + (l.x0 + ix).wrapping_add_signed(dx) * h;
                        *p = (start(a.h), if deformed.is_empty() { start(b.h) } else { iy + ix * second.h });
                    }
                    let coefficients = if s == 0 { Some(&mut coefficients) } else { None };
                    planes.two_windows(a, second, &at[..count], ws, coefficients, |k, plane, _, level| {
                        results[k] += 1;
                        size[k] *= level.size / reference;
                        if shifts.len() == 1 {
                            let f = size[k];
                            total[nr[k] * n..(nr[k] + 1) * n].iter_mut().zip(plane).for_each(|(t, p)| *t += p * f);
                            sums[nr[k]][0] += level.offset * f;
                        } else {
                            product[k * n..(k + 1) * n].iter_mut().zip(plane).for_each(|(t, p)| *t = if s == 0 { *p } else { *t * p });
                        }
                    });
                    if s == 0 {
                        constant = ws.constant;
                    }
                }
                for k in 0..count {
                    if shifts.len() > 1 && results[k] == shifts.len() {
                        total[nr[k] * n..(nr[k] + 1) * n].iter_mut().zip(&product[k * n..]).for_each(|(t, p)| *t += p * size[k]);
                    }
                    if !constant[k] {
                        sums[nr[k]][1] += coefficients[k];
                        sums[nr[k]][2] += 1.0;
                    }
                }
            },
        );
        Ok(())
    }

    /// u, v (NaN without a peak) and the mean correlation coefficient of all windows. weight: for the correlation matrix. In the
    /// first pass against the autocorrelation, later they limit the search area: outside of it, the matrix gets its mean value
    pub fn result(&self, weight: Option<&[f32]>, gauss_2d: bool, card: Option<&mut Card>) -> Result<Vec<[f32; 3]>, String> {
        let l = &self.set.layout;
        let (n, count) = (l.ia * l.ia, l.ny * l.nx);
        let limited = self.set.field.is_some();
        if !self.on_card {
            return Ok(peaks(l.ia, &self.total, &self.sums, weight, limited, gauss_2d));
        }
        let card = card.ok_or("the graphics card is missing")?;
        let part = ((64 << 20) / (4 * n)).max(1);
        let mut all = Vec::with_capacity(count);
        for first in (0..count).step_by(part) {
            all.extend(card.ensemble_read(first, part.min(count - first), n, |total, sums| peaks(l.ia, total, sums, weight, limited, gauss_2d))?);
        }
        Ok(all)
    }

    pub fn window_size(&self) -> usize {
        self.set.layout.ia
    }

    /// ny, nx
    pub fn windows(&self) -> (usize, usize) {
        (self.set.layout.ny, self.set.layout.nx)
    }
}

fn peaks(ia: usize, total: &[f32], sums: &[Sums], weight: Option<&[f32]>, limited: bool, gauss_2d: bool) -> Vec<[f32; 3]> {
    let n = ia * ia;
    total.par_chunks(n).zip(sums).with_min_len(64).map_init(|| vec![0.0f32; n], |weighted, (matrix, sums)| {
        let mut matrix = &matrix[..n];
        if let Some(w) = weight {
            let add = if limited { -matrix.iter().map(|&v| v as f64).sum::<f64>() as f32 / n as f32 } else { sums[0] };
            for ((o, &m), &w) in weighted.iter_mut().zip(matrix).zip(w) {
                *o = (m + add) * w;
            }
            matrix = weighted;
        }
        let (lo, hi) = range(matrix);
        let coefficient = sums[1] / sums[2].max(1.0);
        if !(hi > lo) {
            return [f32::NAN, f32::NAN, coefficient];
        }
        let i = matrix.iter().position(|&v| v == hi).unwrap();
        let (x, y, _) = fit(ia, i, gauss_2d, |i| (matrix[i] - lo) / (hi - lo) * 255.0);
        [x, y, coefficient]
    }).collect()
}
