//! Wavelet transform (bior6.8) for the optical flow (wofv.rs). The same matrices as +wOFV/filter_matrices.m, but only the
//! values that are not 0: every level of the transform is a short filter, with other values at the borders.
use std::collections::HashMap;
use std::sync::{Arc, Mutex, OnceLock};

/// Number of lines that are calculated at the same time
pub const L: usize = 32;
pub type Lanes = [f32; L];

/// Matrix with a few values per row that are not 0
#[derive(Clone)]
struct Sparse {
    columns: usize,
    rows: Vec<Vec<(usize, f64)>>,
}

impl Sparse {
    fn times(&self, b: &Sparse) -> Sparse {
        let mut sum = vec![0.0; b.columns];
        let rows = self.rows.iter().map(|row| {
            let (mut lo, mut hi) = (b.columns, 0);
            for &(k, v) in row {
                for &(j, w) in &b.rows[k] {
                    sum[j] += v * w;
                    (lo, hi) = (lo.min(j), hi.max(j + 1));
                }
            }
            (lo..hi).filter_map(|j| {
                let v = std::mem::take(&mut sum[j]);
                (v != 0.0).then_some((j, v))
            }).collect()
        }).collect();
        Sparse { columns: b.columns, rows }
    }
}

/// The same for the calculation: the values of a row are neighbours
#[derive(Default)]
pub struct Band {
    /// first column, position of the first value, number of values
    rows: Vec<(u32, u32, u32)>,
    values: Vec<f32>,
}

impl Band {
    fn new(s: &Sparse) -> Band {
        let mut b = Band { rows: Vec::new(), values: Vec::new() };
        let largest = s.rows.iter().flatten().fold(0.0f64, |m, v| m.max(v.1.abs()));
        for row in &s.rows {
            let used = || row.iter().filter(|v| v.1.abs() > 1e-9 * largest).map(|v| v.0);
            let (lo, hi) = (used().min().unwrap_or(0), used().max().map_or(0, |v| v + 1));
            let start = b.values.len();
            b.values.resize(start + hi - lo.min(hi), 0.0);
            for &(j, v) in row.iter().filter(|v| (lo..hi).contains(&v.0)) {
                b.values[start + j - lo] = v as f32;
            }
            // most rows have the same values as the row before or the one before that
            let same = b.rows.iter().rev().take(2).find(|r| r.2 as usize == b.values.len() - start && {
                let (from, n) = (r.1 as usize, r.2 as usize);
                b.values[from..from + n].iter().zip(&b.values[start..]).all(|(a, b)| (a - b).abs() as f64 <= 1e-7 * largest)
            }).map(|r| r.1);
            let n = (b.values.len() - start) as u32;
            if same.is_some() {
                b.values.truncate(start);
            }
            b.rows.push((lo as u32, same.unwrap_or(start as u32), n));
        }
        b
    }

    pub fn height(&self) -> usize {
        self.rows.len()
    }

    /// to = self * from (add: to += factor * self * from)
    #[inline(always)]
    fn general<const ADD: bool>(&self, from: &[Lanes], to: &mut [Lanes], factor: f32) {
        for (&(first, start, n), to) in self.rows.iter().zip(to) {
            let mut sum = [0.0f32; L];
            let from = &from[first as usize..(first + n) as usize];
            for (c, x) in self.values[start as usize..(start + n) as usize].iter().zip(from) {
                for l in 0..L {
                    sum[l] = x[l].mul_add(*c, sum[l]);
                }
            }
            if ADD {
                for l in 0..L {
                    to[l] = sum[l].mul_add(factor, to[l]);
                }
            } else {
                *to = sum;
            }
        }
    }

    pub fn apply(&self, from: &[Lanes], to: &mut [Lanes]) {
        self.general::<false>(from, to, 1.0)
    }

    pub fn add(&self, from: &[Lanes], to: &mut [Lanes], factor: f32) {
        self.general::<true>(from, to, factor)
    }
}

/// One level of the transform, k values <-> k/2 coarse and k/2 fine values
#[derive(Default)]
pub struct Level {
    /// signal -> coarse, signal -> fine
    pub low: Band,
    pub high: Band,
    /// the same with the other filters (matrix FR in filter_matrices.m)
    pub low_r: Band,
    pub high_r: Band,
    /// coarse -> signal, fine -> signal
    pub from_low: Band,
    pub from_high: Band,
}

/// Everything for signals with n values
pub struct Tables {
    /// levels[j]: k = 2^j (j = 0 is not used)
    pub levels: Vec<Level>,
    /// derivatives[j][d]: derivative of order d of a signal with m = 2^j values that stands for a signal with n values, m <= n/2
    pub derivatives: Vec<[Band; 5]>,
    /// for Level::curvature in wofv.rs, calculated when it is needed for the first time
    pub curvature: OnceLock<[Vec<f64>; 4]>,
}

fn filters() -> [Vec<f64>; 4] {
    let whole = |half: &[f64]| -> Vec<f64> { half.iter().chain(half.iter().rev().skip(1)).copied().collect() };
    let low = whole(&[0.00190883173648, -0.00191428612909, -0.01699063986760, 0.01193456527973, 0.04973290349094, -0.07726317316720, -0.09405920349574, 0.42079628460983, 0.82592299745840]);
    let low_r = whole(&[0.01442628250562, 0.01446750489680, -0.07872200106263, -0.04036797903034, 0.41784910915027, 0.75890772945365]);
    let sign = |k: usize| if k % 2 == 0 { 1.0 } else { -1.0 };
    let high = low_r.iter().enumerate().map(|(k, v)| -v * sign(k)).collect();
    let high_r = low.iter().enumerate().map(|(k, v)| v * sign(k)).collect();
    [low, high, low_r, high_r]
}

/// filter_matrix in filter_matrices.m, only every second row if step = 2
fn filter_matrix(f: &[f64], n: usize, first: usize, step: usize) -> Sparse {
    let (h, n) = ((f.len() / 2) as isize, n as isize);
    let rows = (first as isize..n).step_by(step).map(|i| {
        let mut row = vec![0.0; n as usize];
        for k in -h..=h {
            let p = i + 1 - k;
            let mut q = (p - 1).rem_euclid(n) + 1;
            if p < 1 {
                q = n + 2 - q;
                if q == n + 1 { q = n - 1 }
            } else if p > n {
                q = n - q;
                if q == 0 { q = 2 }
            }
            row[q as usize - 1] += f[(k + h) as usize];
        }
        row.into_iter().enumerate().filter(|v| v.1 != 0.0).collect()
    }).collect();
    Sparse { columns: n as usize, rows }
}

/// Solve a * x = b (Gauss), several right sides
fn solve(mut a: Vec<Vec<f64>>, mut b: Vec<Vec<f64>>) -> Vec<Vec<f64>> {
    let n = a.len();
    for i in 0..n {
        let p = (i..n).max_by(|&p, &q| a[p][i].abs().total_cmp(&a[q][i].abs())).unwrap();
        a.swap(i, p);
        b.swap(i, p);
        for r in 0..n {
            let f = a[r][i] / a[i][i];
            if r != i && f != 0.0 {
                let (ai, bi) = (a[i].clone(), b[i].clone());
                a[r].iter_mut().zip(&ai).skip(i).for_each(|(v, w)| *v -= f * w);
                b[r].iter_mut().zip(&bi).for_each(|(v, w)| *v -= f * w);
            }
        }
    }
    for i in 0..n {
        let f = a[i][i];
        b[i].iter_mut().for_each(|v| *v /= f);
    }
    b
}

/// derivative_filter in filter_matrices.m
fn derivative_filter(f: &[f64], d: i32) -> Vec<f64> {
    let n = f.len() as isize;
    let size = 2 * n - 1;
    let c = |lag: isize| -> f64 { (0..n).filter(|k| (0..n).contains(&(k + lag))).map(|k| f[k as usize] * f[(k + lag) as usize]).sum() };
    let value = 0.5f64.powi(d);
    // eigenvector of the eigenvalue 2^-d: inverse iteration
    let h: Vec<Vec<f64>> = (0..size).map(|k| (0..size).map(|m| c((m + 1 - n) - 2 * (k + 1 - n)) - if k == m { value + 1e-9 } else { 0.0 }).collect()).collect();
    let mut x: Vec<Vec<f64>> = (0..size).map(|k| vec![if d % 2 == 0 { 1.0 } else { (k + 1 - n) as f64 } + 0.1 * ((k * k) % 7) as f64]).collect();
    for _ in 0..6 {
        x = solve(h.clone(), x);
        let s = x.iter().fold(0.0f64, |m, v| m.max(v[0].abs()));
        x.iter_mut().for_each(|v| v[0] /= s);
    }
    let mut j: Vec<f64> = x.into_iter().map(|v| v[0]).collect();
    if d % 2 == 1 {
        j[n as usize - 1] = 0.0;
    }
    let moment: f64 = j.iter().enumerate().map(|(k, v)| ((k as isize + 1 - n) as f64).powi(d) * v).sum();
    let factor = (1..=d).product::<i32>() as f64 * if d % 2 == 0 { 1.0 } else { -1.0 } / moment;
    j.iter().map(|v| v * factor).collect()
}

/// coarse -> signal and fine -> signal: the inverse of low and high
fn inverse(k: usize, low: &Sparse, high: &Sparse) -> [Sparse; 2] {
    let rows: Vec<Vec<f64>> = low.rows.iter().chain(&high.rows).map(|row| {
        let mut all = vec![0.0; k];
        row.iter().for_each(|&(j, v)| all[j] = v);
        all
    }).collect();
    let one = (0..k).map(|i| (0..k).map(|j| (i == j) as u8 as f64).collect()).collect();
    let x = solve(rows, one);
    [0, k / 2].map(|from| Sparse {
        columns: k / 2,
        rows: x.iter().map(|r| r[from..from + k / 2].iter().copied().enumerate().filter(|v| v.1.abs() > 1e-13).collect()).collect(),
    })
}

/// The inverse of a long signal has the same values as the one of a short signal, only the regular part in the middle is longer
fn longer(short: &Sparse, k: usize) -> Sparse {
    let n = short.rows.len();
    let rows = (0..k).map(|i| {
        let (from, shift) = if i < n / 2 { (i, 0) } else if i >= k - n / 2 { (i + n - k, (k - n) / 2) } else {
            let from = n / 2 + i % 2;
            (from, (i - from) / 2)
        };
        short.rows[from].iter().map(|&(j, v)| (j + shift, v)).collect()
    }).collect();
    Sparse { columns: k / 2, rows }
}

static TABLES: Mutex<Option<HashMap<usize, Arc<Tables>>>> = Mutex::new(None);

impl Tables {
    /// n = 2^j. The tables stay in the memory
    pub fn get(n: usize) -> Arc<Tables> {
        let mut all = TABLES.lock().unwrap_or_else(|e| e.into_inner());
        all.get_or_insert_with(HashMap::new).entry(n).or_insert_with(|| Arc::new(Tables::new(n))).clone()
    }

    fn new(n: usize) -> Tables {
        let [low, high, low_r, high_r] = filters();
        let mut levels = vec![Level::default()];
        let mut exact = Vec::new(); // low_r and from_low of all levels
        let mut short: Option<[Sparse; 2]> = None;
        for j in 1..=n.trailing_zeros() {
            let k = 1usize << j;
            let half = |f: &[f64], first| filter_matrix(f, k, first, 2);
            let (l, h, lr) = (half(&low, 0), half(&high, 1), half(&low_r, 0));
            let [from_low, from_high] = match &short {
                Some(short) => short.each_ref().map(|s| longer(s, k)),
                None => inverse(k, &l, &h),
            };
            levels.push(Level {
                low: Band::new(&l), high: Band::new(&h), low_r: Band::new(&lr), high_r: Band::new(&half(&high_r, 1)),
                from_low: Band::new(&from_low), from_high: Band::new(&from_high),
            });
            if k == 64 { // all longer ones are made from this one
                short = Some([from_low.clone(), from_high]);
            }
            exact.push((lr, from_low));
        }
        // derivative at the finest level, then level by level for the coarser signals
        let mut now: Vec<Sparse> = (0..5).map(|d| filter_matrix(&derivative_filter(&low_r, d), n, 0, 1)).collect();
        let mut derivatives = Vec::new();
        for (low_r, from_low) in exact.iter().rev() {
            now = now.iter().map(|q| low_r.times(q).times(from_low)).collect();
            derivatives.push(std::array::from_fn(|d| Band::new(&now[d])));
        }
        derivatives.reverse();
        Tables { levels, derivatives, curvature: OnceLock::new() }
    }

    /// All filters for the graphics card: rows (first column, first value, number of values) and values.
    /// The first 352 rows tell where the rows of a filter start: 6 * level + (low, high, low_r, high_r, from_low, from_high),
    /// 192 + 5 * level + order of the derivative
    pub fn for_card(&self) -> (Vec<[u32; 4]>, Vec<f32>) {
        let (mut rows, mut values) = (vec![[0; 4]; 352], Vec::new());
        let mut add = |place: usize, b: &Band| {
            rows[place][0] = rows.len() as u32;
            rows.extend(b.rows.iter().map(|r| [r.0, r.1 + values.len() as u32, r.2, 0]));
            values.extend(&b.values);
        };
        for (j, l) in self.levels.iter().enumerate() {
            [&l.low, &l.high, &l.low_r, &l.high_r, &l.from_low, &l.from_high].into_iter().enumerate().for_each(|(k, b)| add(6 * j + k, b));
        }
        for (j, all) in self.derivatives.iter().enumerate() {
            all.iter().enumerate().for_each(|(d, b)| add(192 + 5 * j + d, b));
        }
        (rows, values)
    }

    /// Wavelet coefficients -> signal, both with m values. work: at least m values
    pub fn synthesis(&self, x: &mut [Lanes], work: &mut [Lanes]) {
        for level in &self.levels[1..=x.len().trailing_zeros() as usize] {
            let k = level.from_low.height();
            level.from_low.apply(&x[..k / 2], &mut work[..k]);
            level.from_high.add(&x[k / 2..k], &mut work[..k], 1.0);
            x[..k].copy_from_slice(&work[..k]);
        }
    }

    /// Signal -> wavelet coefficients. r: with the other filters
    pub fn analysis(&self, x: &mut [Lanes], work: &mut [Lanes], r: bool) {
        for level in self.levels[1..=x.len().trailing_zeros() as usize].iter().rev() {
            let k = level.from_low.height();
            let (low, high) = if r { (&level.low_r, &level.high_r) } else { (&level.low, &level.high) };
            low.apply(&x[..k], &mut work[..k / 2]);
            high.apply(&x[..k], &mut work[k / 2..k]);
            x[..k].copy_from_slice(&work[..k]);
        }
    }

    /// Coarse signal with m values (start of x) -> x.len() values
    pub fn finer(&self, m: usize, x: &mut [Lanes], work: &mut [Lanes]) {
        for level in &self.levels[m.trailing_zeros() as usize + 1..=x.len().trailing_zeros() as usize] {
            let k = level.from_low.height();
            level.from_low.apply(&x[..k / 2], &mut work[..k]);
            x[..k].copy_from_slice(&work[..k]);
        }
    }

    /// Signal -> coarse signal with m values (start of x)
    pub fn coarser(&self, m: usize, x: &mut [Lanes], work: &mut [Lanes]) {
        for level in self.levels[m.trailing_zeros() as usize + 1..=x.len().trailing_zeros() as usize].iter().rev() {
            let k = level.from_low.height();
            level.low.apply(&x[..k], &mut work[..k / 2]);
            x[..k / 2].copy_from_slice(&work[..k / 2]);
        }
    }

    /// Signal (x) -> m wavelet coefficients of the coarse signal
    pub fn to_wavelets(&self, m: usize, x: &mut [Lanes], to: &mut [Lanes], work: &mut [Lanes]) {
        self.coarser(m, x, work);
        self.analysis(&mut x[..m], work, false);
        to.copy_from_slice(&x[..m]);
    }

    /// m wavelet coefficients (x) -> signal
    pub fn from_wavelets(&self, m: usize, x: &mut [Lanes], to: &mut [Lanes], work: &mut [Lanes]) {
        self.synthesis(x, work);
        to[..m].copy_from_slice(x);
        self.finer(m, to, work);
    }
}
