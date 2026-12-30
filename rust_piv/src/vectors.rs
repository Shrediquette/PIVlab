//! Validation, gap filling, smoothing and refinement of the vector grid between the passes.
//! Same calculations as postproc.PIVlab_postproc, misc.inpaint_nans, misc.smoothn and interp2 'spline'.
use crate::grid::Grid;
use rayon::prelude::*;

/// misc.inpaint_nans, methods 0 and 4: replace NaN by a least squares fit to the neighbours.
pub fn inpaint(a: &Grid, method: u8) -> Grid {
    let (n, m) = (a.h, a.w);
    let mut index = vec![usize::MAX; n * m]; // number of the unknown
    let mut unknown = Vec::new();
    for (i, v) in a.d.iter().enumerate() {
        if v.is_nan() {
            index[i] = unknown.len();
            unknown.push(i);
        }
    }
    let mut out = a.clone();
    if unknown.is_empty() || unknown.len() == n * m {
        return out;
    }
    // equations: sum(coefficient * unknown) = right side
    let mut rows: Vec<(Vec<(usize, f64)>, f64)> = Vec::new();
    let mut add_row = |terms: &[(usize, f64)]| {
        let (mut coef, mut rhs): (Vec<(usize, f64)>, f64) = (Vec::new(), 0.0);
        for &(node, c) in terms {
            if index[node] == usize::MAX {
                rhs -= c * a.d[node] as f64;
            } else {
                coef.push((index[node], c));
            }
        }
        if !coef.is_empty() {
            rows.push((coef, rhs));
        }
    };
    let neighbours = |i: usize| {
        let (r, c) = (i % n, i / n);
        let mut l = Vec::with_capacity(4);
        if r > 0 { l.push(i - 1) }
        if r + 1 < n { l.push(i + 1) }
        if c > 0 { l.push(i - n) }
        if c + 1 < m { l.push(i + n) }
        l
    };
    if method == 4 {
        // springs to the horizontal and vertical neighbours, every spring once
        for &i in &unknown {
            for j in neighbours(i) {
                if index[j] == usize::MAX || i < j {
                    add_row(&[(i, 1.0), (j, -1.0)]);
                }
            }
        }
    } else {
        // second derivative = 0 at every NaN and its neighbours
        let mut nodes: Vec<usize> = unknown.iter().flat_map(|&i| neighbours(i)).chain(unknown.iter().copied()).collect();
        nodes.sort_unstable();
        nodes.dedup();
        for i in nodes {
            let (r, c) = (i % n, i / n);
            let mut terms = Vec::with_capacity(5);
            let mut centre = 0.0;
            if r > 0 && r + 1 < n {
                terms.extend([(i - 1, 1.0), (i + 1, 1.0)]);
                centre -= 2.0;
            }
            if c > 0 && c + 1 < m {
                terms.extend([(i - n, 1.0), (i + n, 1.0)]);
                centre -= 2.0;
            }
            if centre != 0.0 {
                terms.push((i, centre));
                add_row(&terms);
            }
        }
    }
    let x = least_squares(&rows, unknown.len());
    for (k, &i) in unknown.iter().enumerate() {
        out.d[i] = x[k] as f32;
    }
    out
}

/// Conjugate gradients for the least squares problem (CGLS)
fn least_squares(rows: &[(Vec<(usize, f64)>, f64)], n: usize) -> Vec<f64> {
    let transposed = |r: &[f64]| {
        let mut s = vec![0.0; n];
        for ((coef, _), v) in rows.iter().zip(r) {
            for &(j, c) in coef {
                s[j] += c * v;
            }
        }
        s
    };
    let mut x = vec![0.0; n];
    let mut r: Vec<f64> = rows.iter().map(|q| q.1).collect();
    let mut s = transposed(&r);
    let mut p = s.clone();
    let mut gamma: f64 = s.iter().map(|v| v * v).sum();
    let stop = gamma * 1e-22;
    for _ in 0..20 * n + 100 {
        if gamma <= stop || gamma == 0.0 {
            break;
        }
        let q: Vec<f64> = rows.iter().map(|(coef, _)| coef.iter().map(|&(j, c)| c * p[j]).sum()).collect();
        let alpha = gamma / q.iter().map(|v| v * v).sum::<f64>();
        for j in 0..n {
            x[j] += alpha * p[j];
        }
        for (a, b) in r.iter_mut().zip(&q) {
            *a -= alpha * b;
        }
        s = transposed(&r);
        let g: f64 = s.iter().map(|v| v * v).sum();
        let beta = g / gamma;
        for j in 0..n {
            p[j] = s[j] + beta * p[j];
        }
        gamma = g;
    }
    x
}

const LANES: usize = 16;

/// Median of 5 x 5 values, mirrored at the edges (medfilt2 with 'symmetric'). 16 results at once.
fn median5(a: &Grid) -> Grid {
    let (h, w) = (a.h, a.w);
    let mirror = |i: isize, n: usize| {
        let n = n as isize;
        let k = i.rem_euclid(2 * n);
        (if k < n { k } else { 2 * n - 1 - k }) as usize
    };
    let (ph, pw) = (h + 4 + LANES, w + 4);
    let mut p = vec![0.0f32; ph * pw]; // with margin
    for x in 0..pw {
        let source = a.col(mirror(x as isize - 2, w));
        for y in 0..h + 4 {
            p[y + x * ph] = source[mirror(y as isize - 2, h)];
        }
    }
    #[inline(always)]
    fn order(l: &mut [[f32; LANES]; 14], i: usize, j: usize) {
        let (a, b) = (l[i], l[j]);
        for k in 0..LANES {
            l[i][k] = if a[k] < b[k] { a[k] } else { b[k] };
            l[j][k] = if a[k] < b[k] { b[k] } else { a[k] };
        }
    }
    let mut out = Grid::new(h, w);
    out.d.par_chunks_mut(h).enumerate().with_min_len(16).for_each(|(x, out)| {
        for y in (0..h).step_by(LANES) {
            let get = |k: usize| -> [f32; LANES] {
                let o = y + k % 5 + (x + k / 5) * ph;
                p[o..o + LANES].try_into().unwrap()
            };
            // keep 14 values, remove the smallest and the largest, add the next one, ...
            let mut l = [[0.0f32; LANES]; 14];
            for (k, v) in l.iter_mut().enumerate() {
                *v = get(k);
            }
            let mut n = 14;
            let mut next = 14;
            loop {
                for i in 1..n { order(&mut l, 0, i) }
                for i in 1..n - 1 { order(&mut l, i, n - 1) }
                if n == 3 { break }
                l[0] = get(next);
                next += 1;
                n -= 1;
            }
            let k = LANES.min(h - y);
            out[y..y + k].copy_from_slice(&l[1][..k]);
        }
    });
    out
}

/// postproc.PIVlab_postproc with the settings between the passes: normalized median test (5), standard deviation (8)
pub fn validate(u: &mut Grid, v: &mut Grid) {
    let deviation = |g: &Grid| -> Vec<f32> {
        let filled = inpaint(g, 0);
        let med = median5(&filled);
        let mut fluct = filled;
        for (f, m) in fluct.d.iter_mut().zip(&med.d) {
            *f = (*f - m).abs();
        }
        let res = median5(&fluct);
        fluct.d.iter().zip(&res.d).map(|(f, r)| f / (r + 0.1)).collect()
    };
    let (du, dv) = rayon::join(|| deviation(u), || deviation(v));
    for i in 0..u.d.len() {
        if (du[i] * du[i] + dv[i] * dv[i]).sqrt() > 5.0 {
            u.d[i] = f32::NAN;
            v.d[i] = f32::NAN;
        }
    }
    for g in [&mut *u, &mut *v] {
        let good: Vec<f64> = g.d.iter().filter(|a| !a.is_nan()).map(|&a| a as f64).collect();
        let n = good.len() as f64;
        let mean = good.iter().sum::<f64>() / n;
        let std = (good.iter().map(|a| (a - mean).powi(2)).sum::<f64>() / (n - 1.0).max(1.0)).sqrt();
        let (lo, hi) = ((mean - 8.0 * std) as f32, (mean + 8.0 * std) as f32);
        for a in g.d.iter_mut() {
            if *a < lo || *a > hi {
                *a = f32::NAN;
            }
        }
    }
    for i in 0..u.d.len() {
        if u.d[i].is_nan() || v.d[i].is_nan() {
            u.d[i] = f32::NAN;
            v.d[i] = f32::NAN;
        }
    }
}

/// Matrix of the cosine transform (row = frequency)
fn cosines(n: usize) -> Vec<f64> {
    let mut c = vec![0.0; n * n];
    for k in 0..n {
        let f = if k == 0 { (1.0 / n as f64).sqrt() } else { (2.0 / n as f64).sqrt() };
        for i in 0..n {
            c[k * n + i] = f * (std::f64::consts::PI * (i as f64 + 0.5) * k as f64 / n as f64).cos();
        }
    }
    c
}

/// Multiply matrix m (rows x cols, row by row) with every column of a (cols x n); the result is transposed (n x rows).
/// transpose_m: use m' instead
fn apply(m: &[f64], rows: usize, cols: usize, transpose_m: bool, a: &[f64], n: usize) -> Vec<f64> {
    // out is stored column by column: column r (length n) = sum over c of m(r,c) * row c of a
    // -> work with a transposed, so that the inner loop is over neighbours in memory
    let mut at = vec![0.0; cols * n];
    for j in 0..n {
        for i in 0..cols {
            at[i * n + j] = a[j * cols + i];
        }
    }
    let mut out = vec![0.0; rows * n];
    for r in 0..rows {
        let o = &mut out[r * n..(r + 1) * n];
        for c in 0..cols {
            let f = if transpose_m { m[c * rows + r] } else { m[r * cols + c] };
            if f == 0.0 { continue }
            for (x, y) in o.iter_mut().zip(&at[c * n..(c + 1) * n]) {
                *x += f * y;
            }
        }
    }
    out
}

/// misc.smoothn(y, s) for data without gaps. s = None: smoothing parameter from generalized cross-validation
pub fn smooth(y: &Grid, s: Option<f64>) -> Grid {
    let (h, w) = (y.h, y.w);
    let (ch, cw) = (cosines(h), cosines(w));
    let data: Vec<f64> = y.d.iter().map(|&v| v as f64).collect();
    let t = apply(&ch, h, h, false, &data, w); // w x h
    let mut dct = apply(&cw, w, w, false, &t, h); // h x w
    let mut l2 = vec![0.0; h * w];
    let pi = std::f64::consts::PI;
    for x in 0..w {
        for i in 0..h {
            let l = -2.0 * (2.0 - (pi * i as f64 / h as f64).cos() - (pi * x as f64 / w as f64).cos());
            l2[i + x * h] = l * l;
        }
    }
    let s = s.unwrap_or_else(|| {
        let n = (h * w) as f64;
        let bound = |hm: f64| (((1.0 + (1.0 + 8.0 * hm).sqrt()) / 4.0 / hm).powi(2) - 1.0) / 16.0;
        let score = |p: f64| {
            let s = 10f64.powf(p);
            let (mut rss, mut tr) = (0.0, 0.0);
            for (d, l) in dct.iter().zip(&l2) {
                let g = 1.0 / (1.0 + s * l);
                rss += (d * (g - 1.0)).powi(2);
                tr += g;
            }
            rss / n / (1.0 - tr / n).powi(2)
        };
        10f64.powf(minimize_last(score, bound(0.99).log10(), bound(1e-6).log10(), 0.1))
    });
    for (d, l) in dct.iter_mut().zip(&l2) {
        *d /= 1.0 + s * l;
    }
    let t = apply(&ch, h, h, true, &dct, w);
    let z = apply(&cw, w, w, true, &t, h);
    Grid { h, w, d: z.iter().map(|&v| v as f32).collect() }
}

/// Brent's minimum search (the method of fminbnd). Returns the last tested position, not the best one:
/// smoothn also continues with the last one that was tested.
fn minimize_last(f: impl Fn(f64) -> f64, mut a: f64, mut b: f64, tol: f64) -> f64 {
    let c = 0.5 * (3.0 - 5f64.sqrt());
    let eps = f64::EPSILON.sqrt();
    let mut x = a + c * (b - a);
    let (mut v, mut w) = (x, x);
    let (mut d, mut e) = (0.0f64, 0.0f64);
    let mut fx = f(x);
    let (mut fv, mut fw) = (fx, fx);
    let mut last = x;
    for _ in 0..500 {
        let xm = 0.5 * (a + b);
        let tol1 = eps * x.abs() + tol / 3.0;
        let tol2 = 2.0 * tol1;
        if (x - xm).abs() <= tol2 - 0.5 * (b - a) {
            break;
        }
        let mut golden = true;
        if e.abs() > tol1 {
            let r = (x - w) * (fx - fv);
            let mut q = (x - v) * (fx - fw);
            let mut p = (x - v) * q - (x - w) * r;
            q = 2.0 * (q - r);
            if q > 0.0 { p = -p }
            q = q.abs();
            let r = e;
            e = d;
            if p.abs() < (0.5 * q * r).abs() && p > q * (a - x) && p < q * (b - x) {
                d = p / q;
                let u = x + d;
                if u - a < tol2 || b - u < tol2 {
                    d = if xm >= x { tol1 } else { -tol1 };
                }
                golden = false;
            }
        }
        if golden {
            e = if x >= xm { a - x } else { b - x };
            d = c * e;
        }
        let u = x + if d >= 0.0 { d.abs().max(tol1) } else { -d.abs().max(tol1) };
        let fu = f(u);
        last = u;
        if fu <= fx {
            if u >= x { a = x } else { b = x }
            v = w; fv = fw;
            w = x; fw = fx;
            x = u; fx = fu;
        } else {
            if u < x { a = u } else { b = u }
            if fu <= fw || w == x {
                v = w; fv = fw;
                w = u; fw = fu;
            } else if fu <= fv || v == x || v == w {
                v = u; fv = fu;
            }
        }
    }
    last
}

/// Cubic spline (not-a-knot, as in MATLAB) through equally spaced values, knots 0, 1, 2 ... n-1
struct Spline {
    n: usize,
    /// elimination of the tridiagonal system: factor, diagonal
    steps: Vec<(f64, f64)>,
    /// for every new position: knot, and the weights of value, next value, slope, next slope
    at: Vec<(usize, [f64; 4])>,
}

impl Spline {
    /// q: new positions
    fn new(n: usize, q: &[f64]) -> Self {
        let mut steps = vec![(0.0, 1.0)];
        for i in 1..n {
            let (lower, diagonal) = if i == n - 1 { (2.0, 1.0) } else { (1.0, 4.0) };
            let f = lower / steps[i - 1].1;
            steps.push((f, diagonal - f * if i == 1 { 2.0 } else { 1.0 }));
        }
        let at = q.iter().map(|&p| {
            let i = (p.floor().max(0.0) as usize).min(n.max(2) - 2);
            let t = p - i as f64;
            let (t2, t3) = (t * t, t * t * t);
            (i, [1.0 - 3.0 * t2 + 2.0 * t3, 3.0 * t2 - 2.0 * t3, t - 2.0 * t2 + t3, t3 - t2])
        }).collect();
        Spline { n, steps, at }
    }

    /// y: values at the knots, s: memory with the same length
    fn apply(&self, y: &[f64], s: &mut [f64], out: &mut [f64]) {
        let n = self.n;
        let d = |i: usize| y[i + 1] - y[i];
        // slopes at the knots
        match n {
            1 => {
                out.fill(y[0]);
                return;
            }
            2 => s.fill(d(0)),
            3 => s.copy_from_slice(&[(3.0 * d(0) - d(1)) / 2.0, (d(0) + d(1)) / 2.0, (3.0 * d(1) - d(0)) / 2.0]),
            _ => {
                s[0] = (5.0 * d(0) + d(1)) / 2.0;
                for i in 1..n {
                    let right = if i == n - 1 { (5.0 * d(n - 2) + d(n - 3)) / 2.0 } else { 3.0 * (d(i - 1) + d(i)) };
                    s[i] = right - self.steps[i].0 * s[i - 1];
                }
                s[n - 1] /= self.steps[n - 1].1;
                for i in (0..n - 1).rev() {
                    s[i] = (s[i] - if i == 0 { 2.0 } else { 1.0 } * s[i + 1]) / self.steps[i].1;
                }
            }
        }
        for (o, &(i, w)) in out.iter_mut().zip(&self.at) {
            *o = w[0] * y[i] + w[1] * y[i + 1] + w[2] * s[i] + w[3] * s[i + 1];
        }
    }
}

/// interp2(x_old, y_old, a, x_new, y_new, 'spline'); positions in units of the old grid
pub fn refine(a: &Grid, qy: &[f64], qx: &[f64]) -> Grid {
    let (ny, nx) = (qy.len(), qx.len());
    // every row (the result is transposed), then every column
    let along_x = Spline::new(a.w, qx);
    let mut t = vec![0.0f64; nx * a.h];
    t.par_chunks_mut(nx).enumerate().with_min_len(16).for_each_init(|| (vec![0.0; a.w], vec![0.0; a.w]), |(y, s), (row, out)| {
        for (x, y) in y.iter_mut().enumerate() {
            *y = a.at(row, x) as f64;
        }
        along_x.apply(y, s, out);
    });
    let along_y = Spline::new(a.h, qy);
    let mut out = Grid::new(ny, nx);
    out.d.par_chunks_mut(ny).enumerate().with_min_len(16).for_each_init(|| (vec![0.0; a.h], vec![0.0; a.h], vec![0.0; ny]), |(y, s, z), (column, out)| {
        for (row, y) in y.iter_mut().enumerate() {
            *y = t[column + row * nx];
        }
        along_y.apply(y, s, z);
        for (o, z) in out.iter_mut().zip(z) {
            *o = *z as f32;
        }
    });
    out
}
