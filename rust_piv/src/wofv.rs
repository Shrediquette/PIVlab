//! wOFV.analyze: wavelet-based optical flow (Jassal, Thielicke, Schmidt 2025). The steps are the same as in the MATLAB version
//! (+wOFV), only the matrix products are replaced: the wavelet transform is a series of short filters, see wavelet.rs.
//! All images are stored column by column, as in MATLAB.
use crate::gpu::Card;
use crate::grid::Grid;
use crate::wavelet::{Lanes, Tables, L};
use rayon::prelude::*;
use std::cell::RefCell;
use std::sync::Arc;

pub struct Settings {
    pub eta: f32,
    /// pyramid levels
    pub levels: usize,
    /// size of the median filter, 0 = off
    pub median: usize,
}

/// wOFV.minimize: limits, and number of stored steps
pub const TOLERANCE: f64 = 1e-5;
pub const ITERATIONS: usize = 100;
pub const EVALUATIONS: usize = 300;
pub const STEPS: usize = 8;

#[derive(Default)]
struct Work {
    from: Vec<Lanes>,
    to: Vec<Lanes>,
    more: Vec<Lanes>,
}

thread_local!(static WORK: RefCell<Work> = RefCell::default());

fn space(v: &mut Vec<Lanes>, n: usize) -> &mut [Lanes] {
    if v.len() < n {
        v.resize(n, [0.0; L]);
    }
    &mut v[..n]
}

struct Shared(*mut f32);
unsafe impl Sync for Shared {}

/// Distance between two columns in the memory. With a power of 2, the processor cannot use its whole cache
fn distance(h: usize) -> usize {
    if h >= 128 { h + 16 } else { h }
}

/// Several images of the same size, one after the other
struct Input<'a> {
    d: &'a [f32],
    h: usize,
    /// distance between two columns
    ld: usize,
}

fn input(d: &[f32], h: usize, ld: usize) -> Input<'_> {
    Input { d, h, ld }
}

/// Calculate something with every column of an image (h values), L columns at the same time.
/// f(input, output, work): input h values (all inputs one after the other), output h_out, work: `more` values.
/// count: number of columns. images: so many images are in every input and in the output
/// Result: h_out x count, turned: transposed. ld: distance between two columns of the result
struct Columns {
    images: usize,
    count: usize,
    h_out: usize,
    ld: usize,
    more: usize,
    turned: bool,
    wide: bool,
}

impl Columns {
    fn run(&self, inputs: &[Input], out: &mut [f32], f: impl Fn(&mut [Lanes], &mut [Lanes], &mut [Lanes]) + Sync) {
        let &Columns { images, count, h_out, ld, more, turned, wide } = self;
        let size = ld * if turned { h_out } else { count };
        assert!(out.len() >= images * size && ld >= if turned { count } else { h_out });
        assert!(inputs.iter().all(|i| i.d.len() >= images * i.ld * count));
        let total: usize = inputs.iter().map(|i| i.h).sum();
        let target = Shared(out.as_mut_ptr());
        let blocks = count.div_ceil(L);
        let block = |k: usize| {
            let target = &target;
            let (image, first) = (k / blocks, k % blocks * L);
            WORK.with_borrow_mut(|w| {
                let (from, to, more) = (space(&mut w.from, total), space(&mut w.to, h_out), space(&mut w.more, more));
                let n = L.min(count - first);
                let mut start = 0;
                for i in inputs {
                    pack(&i.d[(image * count + first) * i.ld..], i.ld, n, &mut from[start..start + i.h]);
                    start += i.h;
                }
                f(from, to, more);
                // every block writes other values
                unsafe {
                    let target = target.0.add(image * size);
                    if turned {
                        for (i, row) in to.iter().enumerate() {
                            std::ptr::copy_nonoverlapping(row.as_ptr(), target.add(i * ld + first), n);
                        }
                    } else {
                        for j in 0..n {
                            let column = std::slice::from_raw_parts_mut(target.add((first + j) * ld), h_out);
                            to.iter().zip(column).for_each(|(row, v)| *v = row[j]);
                        }
                    }
                }
            })
        };
        if wide && blocks * images > 1 {
            (0..blocks * images).into_par_iter().for_each(block);
        } else {
            (0..blocks * images).for_each(block);
        }
    }
}

/// The same for one image without space between the columns, result transposed
fn turned(image: &[f32], h: usize, h_out: usize, more: usize, wide: bool, out: &mut [f32], f: impl Fn(&mut [Lanes], &mut [Lanes], &mut [Lanes]) + Sync) {
    let count = image.len() / h;
    Columns { images: 1, count, h_out, ld: count, more, turned: true, wide }.run(&[input(image, h, h)], out, f)
}

/// n columns of an image -> to[row][column]
fn pack(image: &[f32], ld: usize, n: usize, to: &mut [Lanes]) {
    let h = to.len();
    if n < L {
        to.fill([0.0; L]);
    }
    let mut done = 0;
    #[cfg(target_feature = "avx2")]
    if n == L {
        done = h / 8 * 8;
        assert!(image.len() >= (L - 1) * ld + h);
        for i in (0..done).step_by(8) {
            for j in (0..L).step_by(8) {
                unsafe { turn8(image.as_ptr().add(j * ld + i), ld, to[i..i + 8].as_mut_ptr().cast::<f32>().add(j)) }
            }
        }
    }
    for j in 0..n {
        for (row, v) in to[done..].iter_mut().zip(&image[j * ld + done..j * ld + h]) {
            row[j] = *v;
        }
    }
}

/// Transpose 8 x 8 values. ld: distance between the columns, the rows of the result have the distance L
#[cfg(target_feature = "avx2")]
#[inline(always)]
unsafe fn turn8(from: *const f32, ld: usize, to: *mut f32) {
    use std::arch::x86_64::*;
    let c: [__m256; 8] = std::array::from_fn(|j| _mm256_loadu_ps(from.add(j * ld)));
    let pair = |a, b| (_mm256_unpacklo_ps(a, b), _mm256_unpackhi_ps(a, b));
    let (a0, a1) = pair(c[0], c[1]);
    let (a2, a3) = pair(c[2], c[3]);
    let (a4, a5) = pair(c[4], c[5]);
    let (a6, a7) = pair(c[6], c[7]);
    let four = |a, b| (_mm256_shuffle_ps::<0x44>(a, b), _mm256_shuffle_ps::<0xEE>(a, b));
    let (b0, b1) = four(a0, a2);
    let (b2, b3) = four(a1, a3);
    let (b4, b5) = four(a4, a6);
    let (b6, b7) = four(a5, a7);
    for (i, (x, y)) in [(b0, b4), (b1, b5), (b2, b6), (b3, b7)].into_iter().enumerate() {
        _mm256_storeu_ps(to.add(i * L), _mm256_permute2f128_ps::<0x20>(x, y));
        _mm256_storeu_ps(to.add((i + 4) * L), _mm256_permute2f128_ps::<0x31>(x, y));
    }
}

/// Do something with every column of several images
fn each_column<const K: usize>(images: [&mut [f32]; K], h: usize, wide: bool, f: impl Fn(usize, [&mut [f32]; K]) -> f64 + Sync) -> f64 {
    let count = images[0].len() / h;
    let all = images.map(|i| {
        assert!(i.len() == h * count);
        Shared(i.as_mut_ptr())
    });
    let one = |j: usize| f(j, all.each_ref().map(|p| unsafe { std::slice::from_raw_parts_mut(p.0.add(j * h), h) }));
    if wide { (0..count).into_par_iter().with_min_len(8).map(one).sum() } else { (0..count).map(one).sum() }
}

/// Coefficients of the cubic spline through n values: n + 2 values. "not-a-knot": the first two and the last two pieces are the same polynomial
fn spline_line(y: &[Lanes], c: &mut [Lanes]) {
    let n = y.len();
    let mut factor = 0.0f32;
    for l in 0..L {
        c[2][l] = (8.0 * y[1][l] - y[0][l] - y[2][l]) / 6.0;
        c[n - 1][l] = (8.0 * y[n - 2][l] - y[n - 1][l] - y[n - 3][l]) / 6.0;
    }
    // c[i-1] + 4 c[i] + c[i+1] = 6 y[i-1]. Forward ...
    let mut factors = vec![0.0f32; n];
    for i in 3..n - 1 {
        factor = 1.0 / (4.0 - factor);
        factors[i] = factor;
        for l in 0..L {
            c[i][l] = (6.0 * y[i - 1][l] - c[i - 1][l]) * factor;
        }
    }
    // ... and back
    for i in (3..n - 1).rev() {
        for l in 0..L {
            c[i][l] -= factors[i] * c[i + 1][l];
        }
    }
    for l in 0..L {
        c[1][l] = 6.0 * y[1][l] - 4.0 * c[2][l] - c[3][l];
        c[0][l] = 6.0 * y[0][l] - 4.0 * c[1][l] - c[2][l];
        c[n][l] = 6.0 * y[n - 2][l] - 4.0 * c[n - 1][l] - c[n - 2][l];
        c[n + 1][l] = 6.0 * y[n - 1][l] - 4.0 * c[n][l] - c[n - 1][l];
    }
}

/// Spline coefficients of an n x n image, after its last row and column were repeated: (n + 3) x (n + 3)
fn spline(image: &[f32], n: usize, wide: bool) -> Vec<f32> {
    let once = |x: &mut [Lanes], c: &mut [Lanes], work: &mut [Lanes]| {
        work[..n].copy_from_slice(x);
        work[n] = x[n - 1];
        spline_line(work, c);
    };
    let mut half = vec![0.0; n * (n + 3)];
    turned(image, n, n + 3, n + 1, wide, &mut half, once);
    let mut all = vec![0.0; (n + 3) * (n + 3)];
    turned(&half, n, n + 3, n + 1, wide, &mut all, once);
    all
}

/// Next level of the image pyramid: smooth, then the values in the middle between two pixels
fn smaller(image: &[f32], n: usize, wide: bool) -> Vec<f32> {
    let once = |x: &mut [Lanes], to: &mut [Lanes], work: &mut [Lanes]| {
        let (smooth, c) = work.split_at_mut(n);
        for i in 0..n {
            for l in 0..L {
                let (a, b) = (if i > 0 { x[i - 1][l] } else { 0.0 }, if i + 1 < n { x[i + 1][l] } else { 0.0 });
                smooth[i][l] = 0.25 * (a + 2.0 * x[i][l] + b);
            }
        }
        spline_line(smooth, c);
        for (k, to) in to.iter_mut().enumerate() {
            let c = &c[2 * k..2 * k + 4];
            for l in 0..L {
                to[l] = (c[0][l] + 23.0 * (c[1][l] + c[2][l]) + c[3][l]) / 48.0;
            }
        }
    };
    let mut half = vec![0.0; n * n / 2];
    turned(image, n, n / 2, 2 * n + 2, wide, &mut half, once);
    let mut all = vec![0.0; n * n / 4];
    turned(&half, n, n / 2, 2 * n + 2, wide, &mut all, once);
    all
}

fn pyramid(image: Vec<f32>, n: usize, levels: usize, wide: bool) -> Vec<Vec<f32>> {
    let mut all = vec![image];
    for k in 1..levels {
        all.push(smaller(&all[k - 1], n >> (k - 1), wide));
    }
    all
}

/// Twice the size (linear interpolation, like imresize) and twice the values: displacement for the next pyramid level
fn enlarge(v: &[f32], n: usize, wide: bool) -> Vec<f32> {
    let once = |x: &mut [Lanes], to: &mut [Lanes], _: &mut [Lanes]| {
        for (i, to) in to.iter_mut().enumerate() {
            let (a, b) = (&x[i / 2], &x[if i % 2 == 0 { (i / 2).saturating_sub(1) } else { (i / 2 + 1).min(n - 1) }]);
            for l in 0..L {
                to[l] = 0.75 * a[l] + 0.25 * b[l];
            }
        }
    };
    let mut half = vec![0.0; 2 * n * n];
    turned(v, n, 2 * n, 0, wide, &mut half, once);
    let mut all = vec![0.0; 4 * n * n];
    turned(&half, n, 2 * n, 0, wide, &mut all, once);
    all.iter_mut().for_each(|v| *v *= 2.0);
    all
}

/// medfilt2(v, [size size], 'symmetric')
fn median(v: &[f32], n: usize, size: usize, wide: bool) -> Vec<f32> {
    let r = (size / 2) as isize;
    let inside = |i: isize| (if i < 0 { -1 - i } else if i >= n as isize { 2 * n as isize - 1 - i } else { i }) as usize;
    let mut out = vec![0.0; n * n];
    each_column([&mut out], n, wide, |j, [out]| {
        let mut window = Vec::with_capacity(size * size);
        for (i, out) in out.iter_mut().enumerate() {
            window.clear();
            for dj in -r..=r {
                let column = &v[inside(j as isize + dj) * n..][..n];
                window.extend((-r..=r).map(|di| column[inside(i as isize + di)]));
            }
            *out = *window.select_nth_unstable_by(size * size / 2, f32::total_cmp).1;
        }
        0.0
    });
    out
}

/// Natural logarithm for x > 0, fast (the compiler calculates 8 values at the same time)
#[inline(always)]
fn ln(x: f32) -> f32 {
    let bits = x.to_bits() as i32;
    let e = (bits - 0x3f3504f3) >> 23; // the rest is between sqrt(1/2) and sqrt(2)
    let r = f32::from_bits((bits - (e << 23)) as u32) - 1.0;
    let z = r * r;
    let mut p = 7.0376836292e-2f32;
    for c in [-1.1514610310e-1, 1.1676998740e-1, -1.2420140846e-1, 1.4249322787e-1, -1.6668057665e-1, 2.0000714765e-1, -2.4999993993e-1, 3.3333331174e-1] {
        p = p.mul_add(r, c);
    }
    let e = e as f32;
    r + (p * r * z - 2.12194440e-4 * e - 0.5 * z) + 0.693359375 * e
}

fn dot(a: &[f32], b: &[f32]) -> f64 {
    a.chunks(4096).zip(b.chunks(4096)).map(|(a, b)| {
        let mut sum = [0.0f32; 32];
        let (x, y) = (a.chunks_exact(32), b.chunks_exact(32));
        let rest: f32 = x.remainder().iter().zip(y.remainder()).map(|(a, b)| a * b).sum();
        for (a, b) in x.zip(y) {
            for l in 0..32 {
                sum[l] = a[l].mul_add(b[l], sum[l]);
            }
        }
        (rest + sum.iter().sum::<f32>()) as f64
    }).sum()
}

/// y += f * x
fn add(y: &mut [f32], x: &[f32], f: f32) {
    y.iter_mut().zip(x).for_each(|(y, x)| *y = x.mul_add(f, *y));
}

fn largest(x: &[f32]) -> f32 {
    x.iter().fold(0.0, |m, v| if v.abs() > m { v.abs() } else { m })
}

/// Everything that is the same for all scales of a pyramid level
pub struct Level<'a> {
    pub n: usize,
    pub eta: f32,
    tables: Arc<Tables>,
    /// spline coefficients of both images
    pub c0: Vec<f32>,
    pub c1: Vec<f32>,
    pub mask: &'a [f32],
    wide: bool,
}

/// Memory for wOFV.functional. Always both directions, one after the other
#[derive(Default)]
struct Memory {
    s: Vec<f32>,
    v: Vec<f32>,
    /// sum of both moved images, and weighted difference
    sum: Vec<f32>,
    q: Vec<f32>,
    part: Vec<f32>,
    more: Vec<f32>,
}

fn sized(v: &mut Vec<f32>, n: usize) -> &mut [f32] {
    v.resize(n, 0.0);
    v
}

/// Position in the image with n + 1 rows (first = 0). Outside: mirrored at the border. Result: first coefficient, weights
#[inline(always)]
fn position(x: f32, n: f32) -> (i32, [f32; 4]) {
    let x = n - (n - x.abs()).abs();
    let i = x.floor().max(0.0).min(n - 1.0); // never NaN
    let t = x - i;
    let r = 1.0 - t;
    let (a, d) = (r * r * r / 6.0, t * t * t / 6.0);
    let b = 2.0 / 3.0 - t * t * (2.0 - t) * 0.5;
    (unsafe { i.to_int_unchecked() }, [a, b, 1.0 - a - b - d, d])
}

#[derive(Default)]
struct Line {
    row: Vec<i32>,
    column: Vec<i32>,
    a: [Vec<f32>; 4],
    b: [Vec<f32>; 4],
}

thread_local!(static LINE: RefCell<Line> = RefCell::default());

impl Level<'_> {
    /// Grey values of column j after the image was moved
    fn moved(&self, c: &[f32], j: usize, v1: &[f32], v2: &[f32], sign: f32, out: &mut [f32]) {
        let (n, size) = (self.n, self.n + 3);
        LINE.with_borrow_mut(|w| {
            w.row.resize(n, 0);
            w.column.resize(n, 0);
            w.a.iter_mut().chain(&mut w.b).for_each(|v| v.resize(n, 0.0));
            fn weights(at: &mut [i32], w: &mut [Vec<f32>; 4], n: usize, x: impl Fn(usize) -> f32) {
                let [w0, w1, w2, w3] = w;
                let (at, w0, w1, w2, w3) = (&mut at[..n], &mut w0[..n], &mut w1[..n], &mut w2[..n], &mut w3[..n]);
                for i in 0..n {
                    let (k, w) = position(x(i), n as f32);
                    (at[i], w0[i], w1[i], w2[i], w3[i]) = (k, w[0], w[1], w[2], w[3]);
                }
            }
            weights(&mut w.row, &mut w.a, n, |i| i as f32 + sign * v1[i]);
            weights(&mut w.column, &mut w.b, n, |i| j as f32 + sign * v2[i]);
            for (at, column) in w.row.iter_mut().zip(&w.column) {
                *at += column * size as i32;
            }
            // 8 pixels together. The positions are always inside: see position
            assert!(n % 8 == 0 && c.len() == size * size && out.len() == n);
            for i in (0..n).step_by(8) {
                let mut sum = [[0.0f32; 4]; 8];
                for (p, sum) in sum.iter_mut().enumerate() {
                    let start = w.row[i + p] as usize;
                    for k in 0..4 {
                        let c: &[f32; 4] = c[start + k * size..start + k * size + 4].try_into().unwrap();
                        let b = w.b[k][i + p];
                        for l in 0..4 {
                            sum[l] = c[l].mul_add(b, sum[l]);
                        }
                    }
                }
                let out: &mut [f32; 8] = (&mut out[i..i + 8]).try_into().unwrap();
                *out = [0.0; 8];
                for k in 0..4 {
                    let a: &[f32; 8] = w.a[k][i..i + 8].try_into().unwrap();
                    for p in 0..8 {
                        out[p] = sum[p][k].mul_add(a[p], out[p]);
                    }
                }
            }
        })
    }

    /// wOFV.functional: value and gradient g. theta: m x m wavelet coefficients of the displacement in y, then in x direction
    fn functional(&self, theta: &[f32], m: usize, g: &mut [f32], memory: &mut Memory) -> f64 {
        let (n, t, wide) = (self.n, &*self.tables, self.wide);
        let mm = m * m;
        let (dm, dn) = (distance(m), distance(n));
        let Memory { s, v, sum, q, part, more } = memory;
        // from the wavelet coefficients to the coarse signal (m x m) ...
        let part = sized(part, 2 * n * dn);
        let s = sized(s, 2 * m * dm);
        let both = |count, h_out, ld, more| Columns { images: 2, count, h_out, ld, more, turned: true, wide };
        let synthesis = |x: &mut [Lanes], to: &mut [Lanes], work: &mut [Lanes]| {
            t.synthesis(x, work);
            to.copy_from_slice(x);
        };
        both(m, m, dm, m).run(&[input(theta, m, m)], part, synthesis);
        both(m, m, dm, m).run(&[input(part, m, dm)], s, synthesis);
        // ... and to the displacement of all pixels. Both images are moved by one half
        let v = sized(v, 2 * n * dn);
        let finer = |x: &mut [Lanes], to: &mut [Lanes], work: &mut [Lanes]| {
            to[..m].copy_from_slice(x);
            t.finer(m, to, work);
        };
        both(m, n, dm, n).run(&[input(s, m, dm)], part, finer);
        both(n, n, dn, n).run(&[input(part, m, dm)], v, |x, to, work| {
            finer(x, to, work);
            to.iter_mut().flatten().for_each(|v| *v *= 0.5);
        });

        // image term
        let (v, eta) = (&v[..], self.eta);
        let mask = self.mask;
        let value = each_column([sized(sum, n * dn), sized(q, n * dn)], dn, wide, |j, [sum, q]| {
            let (sum, q) = (&mut sum[..n], &mut q[..n]);
            let (v1, v2, mask) = (&v[j * dn..][..n], &v[(n + j) * dn..][..n], &mask[j * n..][..n]);
            self.moved(&self.c0, j, v1, v2, -1.0, sum);
            self.moved(&self.c1, j, v1, v2, 1.0, q);
            let mut total = [0.0f32; 16];
            let term = |a: &mut f32, b: &mut f32, mask: f32| {
                let d = (*a - *b) * mask;
                *a += *b;
                let d2 = d * d;
                let alpha = 0.5 * eta + (0.25 * eta * eta + 0.5 * d2).sqrt();
                *b = -0.125 * d / alpha * mask;
                0.25 * (d2 / (2.0 * alpha) - eta * ln(alpha / eta) + alpha - eta)
            };
            let mut border = 0.0;
            for (k, ((a, b), m)) in sum.chunks_exact_mut(16).zip(q.chunks_exact_mut(16)).zip(mask.chunks_exact(16)).enumerate() {
                let mut value = [0.0f32; 16];
                for l in 0..16 {
                    value[l] = term(&mut a[l], &mut b[l], m[l]);
                }
                for l in 0..16 {
                    total[l] += value[l];
                }
                if k == 0 { border += value[0] }
                if k == n / 16 - 1 { border += value[15] }
            }
            // trapezoidal rule: the border counts half
            let value = total.iter().map(|&v| v as f64).sum::<f64>() - 0.5 * border as f64;
            if j == 0 || j == n - 1 { 0.5 * value } else { value }
        });

        // gradient of the image term
        let (sum, q) = (&sum[..], &q[..]);
        let more = sized(more, (2 * n * dn).max(12 * m * dm));
        each_column([&mut more[..2 * n * dn]], dn, wide, |j, [out]| {
            let (k, j) = (j / n, j % n);
            let column = |j: usize| &sum[j * dn..][..n];
            let (q, out) = (&q[j * dn..][..n], &mut out[..n]);
            if k == 0 {
                let s = column(j);
                for i in 1..n - 1 {
                    out[i] = 0.5 * (s[i + 1] - s[i - 1]) * q[i];
                }
                out[0] = (-1.5 * s[0] + 2.0 * s[1] - 0.5 * s[2]) * q[0];
                out[n - 1] = (0.5 * s[n - 3] - 2.0 * s[n - 2] + 1.5 * s[n - 1]) * q[n - 1];
            } else {
                let (f, a, b, c) = if j == 0 { ([-1.5, 2.0, -0.5], column(0), column(1), column(2)) }
                    else if j == n - 1 { ([0.5, -2.0, 1.5], column(n - 3), column(n - 2), column(n - 1)) }
                    else { ([-0.5, 0.0, 0.5], column(j - 1), column(j), column(j + 1)) };
                for i in 0..n {
                    out[i] = (f[0] * a[i] + f[1] * b[i] + f[2] * c[i]) * q[i];
                }
            }
            0.0
        });
        let transform = |x: &mut [Lanes], to: &mut [Lanes], work: &mut [Lanes]| {
            t.coarser(m, x, work);
            t.analysis(&mut x[..m], work, false);
            to.copy_from_slice(&x[..m]);
        };
        both(n, m, dn, n).run(&[input(more, n, dn)], part, transform);
        both(m, m, m, n).run(&[input(part, n, dn)], g, transform);

        // smoothness term (wOFV.viscosity): derivatives in y direction, then in x direction
        let d = &t.derivatives[m.trailing_zeros() as usize];
        let (all, r) = more.split_at_mut(10 * m * dm);
        both(m, 5 * m, dm, 0).run(&[input(s, m, dm)], all, |x, to, _| {
            for (d, to) in d.iter().zip(to.chunks_exact_mut(m)) {
                d.apply(x, to);
            }
        });
        // component, order in y, order in x, factor
        const TERMS: [[(usize, usize, usize, f32); 5]; 2] = [
            [(0, 4, 0, 16.0 / 9.0), (0, 2, 2, 25.0 / 9.0), (0, 0, 4, 1.0), (1, 1, 3, 8.0 / 9.0), (1, 3, 1, 6.0 / 9.0)],
            [(1, 0, 4, 16.0 / 9.0), (1, 2, 2, 25.0 / 9.0), (1, 4, 0, 1.0), (0, 3, 1, 8.0 / 9.0), (0, 1, 3, 6.0 / 9.0)]];
        for (terms, r) in TERMS.iter().zip(r.chunks_exact_mut(m * dm)) {
            // these arrays are transposed: columns = values in x direction
            let inputs = terms.map(|(c, dy, _, _)| input(&all[(5 * c + dy) * m * dm..], m, dm));
            Columns { images: 1, count: m, h_out: m, ld: dm, more: m, turned: true, wide }.run(&inputs, r, |x, to, work| {
                to.fill([0.0; L]);
                for ((_, _, dx, f), x) in terms.iter().zip(x.chunks_exact(m)) {
                    d[*dx].add(x, to, *f);
                }
                t.analysis(to, work, true);
            });
        }
        let part = &mut part[..2 * mm];
        Columns { images: 2, count: m, h_out: m, ld: m, more: m, turned: false, wide }.run(&[input(r, m, dm)], part, |x, to, work| {
            t.analysis(x, work, true);
            to.copy_from_slice(x);
        });
        let smooth = dot(theta, part);
        add(g, part, 1.0);
        value + 0.5 * smooth
    }

    /// First guess of 1/curvature for every wavelet coefficient at the finest scale (m x m), for y and x direction
    fn curvature(&self, i0: &[f32], i1: &[f32]) -> [Vec<f32>; 2] {
        let (n, m, t) = (self.n, self.n / 2, &*self.tables);
        // one-dimensional transform of every single coefficient
        let mut one = vec![0.0; m * m];
        (0..m).for_each(|i| one[i * m + i] = 1.0);
        let mut signal = vec![0.0; m * n];
        Columns { images: 1, count: m, h_out: n, ld: n, more: n, turned: false, wide: self.wide }.run(&[input(&one, m, m)], &mut signal, |x, to, work| {
            t.synthesis(x, work);
            to[..m].copy_from_slice(x);
            t.finer(m, to, work);
        });
        let square: Vec<f64> = signal.chunks_exact(n).map(|c| dot(c, c)).collect();
        let diagonal = |d: usize| -> Vec<f64> {
            let mut all = vec![0.0; m * m];
            Columns { images: 1, count: m, h_out: m, ld: m, more: m, turned: false, wide: self.wide }.run(&[input(&one, m, m)], &mut all, |x, to, work| {
                t.synthesis(x, work);
                t.derivatives[m.trailing_zeros() as usize][d].apply(x, to);
                t.analysis(to, work, true);
            });
            (0..m).map(|i| all[i * m + i] as f64).collect()
        };
        let (d0, d2, d4) = (diagonal(0), diagonal(2), diagonal(4));
        // mean squared gradient of the images
        let mean = |i: usize| (i0[i] + i1[i]) as f64 / 2.0;
        let slope: f64 = (0..n * n).map(|p| {
            let (i, j) = (p % n, p / n);
            let along = |k: usize, step: usize| {
                let (a, b) = (if k > 0 { step } else { 0 }, if k < n - 1 { step } else { 0 });
                (mean(p + b) - mean(p - a)) / ((a + b) / step) as f64
            };
            (along(i, 1).powi(2) + along(j, n).powi(2)) / 2.0
        }).sum::<f64>() / (n * n) as f64;
        let image = 0.25 * slope / self.eta as f64;
        let all = |y: &[f64], x: &[f64]| -> Vec<f32> {
            (0..m * m).map(|p| {
                let (i, j) = (p % m, p / m);
                (1.0 / (image * square[i] * square[j] + 16.0 / 9.0 * y[i] * x[j] + 25.0 / 9.0 * d2[i] * d2[j] + x[i] * y[j])) as f32
            }).collect()
        };
        [all(&d4, &d0), all(&d0, &d4)]
    }

    /// wOFV.minimize
    fn minimize(&self, mut x: Vec<f32>, m: usize, scaling: &[f32], memory: &mut Memory) -> Vec<f32> {
        let size = x.len();
        let mut g = vec![0.0; size];
        let mut f = self.functional(&x, m, &mut g, memory);
        let mut evaluations = 1;
        if largest(&g) as f64 <= TOLERANCE {
            return x;
        }
        // the last steps: step, change of the gradient, their scalar product
        let mut stored: std::collections::VecDeque<(Vec<f32>, Vec<f32>, f64)> = Default::default();
        let mut gamma = 1.0;
        let (mut x_new, mut g_new, mut direction) = (vec![0.0; size], vec![0.0; size], vec![0.0; size]);
        for _ in 0..ITERATIONS {
            direction.iter_mut().zip(&g).for_each(|(d, g)| *d = -g);
            let mut factors = [0.0; STEPS];
            for (k, (s, y, sy)) in stored.iter().enumerate().rev() {
                factors[k] = dot(s, &direction) / sy;
                add(&mut direction, y, -factors[k] as f32);
            }
            direction.iter_mut().zip(scaling).for_each(|(d, h)| *d *= h * gamma as f32);
            for (k, (s, y, sy)) in stored.iter().enumerate() {
                let b = dot(y, &direction) / sy;
                add(&mut direction, s, (factors[k] - b) as f32);
            }
            let slope = dot(&g, &direction);
            if slope > -TOLERANCE {
                return x;
            }
            // step length: shorter steps until the value is small enough
            let longest = largest(&direction) as f64;
            let mut t = 1.0f64;
            let f_old = f;
            loop {
                x_new.iter_mut().zip(&x).zip(&direction).for_each(|((n, x), d)| *n = d.mul_add(t as f32, *x));
                f = self.functional(&x_new, m, &mut g_new, memory);
                evaluations += 1;
                if f <= f_old + 1e-4 * t * slope {
                    break;
                }
                let shorter = if f.is_finite() { cubic_minimum(t, f_old, slope, f, dot(&g_new, &direction)) } else { 0.5 * t };
                t = shorter.max(1e-3 * t).min(0.6 * t);
                if t * longest <= TOLERANCE {
                    return x; // no better value in this direction
                }
            }
            let (mut s, mut y, _) = if stored.len() == STEPS { stored.pop_front().unwrap() } else { (vec![0.0; size], vec![0.0; size], 0.0) };
            s.iter_mut().zip(&direction).for_each(|(s, d)| *s = d * t as f32);
            y.iter_mut().zip(g_new.iter().zip(&g)).for_each(|(y, (a, b))| *y = a - b);
            std::mem::swap(&mut x, &mut x_new);
            std::mem::swap(&mut g, &mut g_new);
            if largest(&g) as f64 <= TOLERANCE || t * longest <= TOLERANCE || (f - f_old).abs() < TOLERANCE || evaluations >= EVALUATIONS {
                return x;
            }
            let sy = dot(&s, &y);
            if sy > 1e-10 {
                gamma = sy / y.iter().zip(scaling).map(|(y, h)| (y * y * h) as f64).sum::<f64>();
                stored.push_back((s, y, sy));
            }
        }
        x
    }
}

/// Minimum of the cubic polynomial with the values f1, f2 and the slopes g1, g2 at 0 and t
pub fn cubic_minimum(t: f64, f1: f64, g1: f64, f2: f64, g2: f64) -> f64 {
    let d = g1 + g2 - 3.0 * (f2 - f1) / t;
    let r = d * d - g1 * g2;
    if r < 0.0 {
        return t / 2.0;
    }
    let r = r.sqrt();
    (t - t * ((g2 + r - d) / (g2 - g1 + 2.0 * r))).clamp(0.0, t)
}

/// Image -> wavelet coefficients of the coarse signal, m x m
fn to_wavelets(v: &[f32], n: usize, m: usize, t: &Tables, wide: bool, theta: &mut [f32]) {
    let transform = |x: &mut [Lanes], to: &mut [Lanes], work: &mut [Lanes]| {
        t.coarser(m, x, work);
        t.analysis(&mut x[..m], work, false);
        to.copy_from_slice(&x[..m]);
    };
    let mut part = vec![0.0; m * n];
    turned(v, n, m, n, wide, &mut part, transform);
    turned(&part, n, m, n, wide, theta, transform);
}

/// Wavelet coefficients, m x m -> image
fn from_wavelets(theta: &[f32], m: usize, n: usize, t: &Tables, wide: bool) -> Vec<f32> {
    let transform = |x: &mut [Lanes], to: &mut [Lanes], work: &mut [Lanes]| {
        t.synthesis(x, work);
        to[..m].copy_from_slice(x);
        t.finer(m, to, work);
    };
    let mut part = vec![0.0; m * n];
    turned(theta, m, n, n, wide, &mut part, transform);
    let mut v = vec![0.0; n * n];
    turned(&part, m, n, n, wide, &mut v, transform);
    v
}

/// wOFV.solve_patch for several patches: displacement in y and x direction. patches: image 1, image 2 and mask, n x n.
/// wide: use all threads for one patch. card: use the graphics card for the search, all patches together
fn solve_patches(patches: Vec<[Vec<f32>; 3]>, n: usize, set: &Settings, wide: bool, mut card: Option<&mut Card>) -> Result<Vec<[Vec<f32>; 2]>, String> {
    let size = n;
    let pyramids: Vec<[Vec<Vec<f32>>; 3]> = patches.into_par_iter().map(|p| p.map(|i| pyramid(i, n, set.levels, wide))).collect();
    let mut velocity: Vec<[Vec<f32>; 2]> = Vec::new();
    let mut m = 1;
    for k in (0..set.levels).rev() {
        let n = n >> k;
        let tables = Tables::get(n);
        let t = &*tables;
        let (levels, curvature): (Vec<Level>, Vec<[Vec<f32>; 2]>) = pyramids.par_iter().map(|[i0, i1, mask]| {
            let level = Level { n, eta: set.eta, tables: tables.clone(), c0: spline(&i0[k], n, wide), c1: spline(&i1[k], n, wide), mask: &mask[k], wide };
            let curvature = level.curvature(&i0[k], &i1[k]);
            (level, curvature)
        }).unzip();
        let mut thetas = vec![vec![0.0; 2 * m * m]; levels.len()];
        thetas.par_iter_mut().zip(&velocity).for_each(|(theta, v)| {
            for (v, theta) in v.iter().zip(theta.chunks_exact_mut(m * m)) {
                to_wavelets(&enlarge(v, n / 2, wide), n, m, t, wide, theta);
            }
        });
        if let Some(card) = card.as_deref_mut() {
            card.flow_level(&levels, size)?;
        }
        loop {
            let scaling: Vec<Vec<f32>> = curvature.par_iter().map(|c| {
                c.iter().flat_map(|c| (0..m).flat_map(move |j| c[j * n / 2..j * n / 2 + m].iter().copied())).collect()
            }).collect();
            match card.as_deref_mut() {
                Some(card) => card.flow_minimize(&levels, size, m, &scaling, &mut thetas)?,
                None => thetas.par_iter_mut().zip(&levels).zip(&scaling).for_each(|((theta, level), scaling)| {
                    *theta = level.minimize(std::mem::take(theta), m, scaling, &mut Memory::default());
                }),
            }
            if m == n / 2 {
                break;
            }
            // finer wavelets start with 0
            thetas.par_iter_mut().for_each(|theta| {
                let mut finer = vec![0.0; 8 * m * m];
                for (to, from) in finer.chunks_exact_mut(4 * m * m).zip(theta.chunks_exact(m * m)) {
                    to.chunks_exact_mut(2 * m).zip(from.chunks_exact(m)).for_each(|(to, from)| to[..m].copy_from_slice(from));
                }
                *theta = finer;
            });
            m *= 2;
        }
        velocity = thetas.par_iter().zip(&levels).map(|(theta, level)| {
            [0, 1].map(|c| {
                let mut v = from_wavelets(&theta[c * m * m..(c + 1) * m * m], m, n, t, wide);
                v.iter_mut().zip(level.mask).for_each(|(v, m)| *v *= m);
                if set.median > 0 { median(&v, n, set.median, wide) } else { v }
            })
        }).collect();
    }
    Ok(velocity)
}

/// wOFV.nuttall
fn nuttall(n: usize) -> Vec<f32> {
    let w = |i: usize| {
        let t = 2.0 * std::f64::consts::PI * i as f64 / (n - 33) as f64;
        (0.355768 - 0.487396 * t.cos() + 0.144232 * (2.0 * t).cos() - 0.012604 * (3.0 * t).cos()).max(1e-4) as f32
    };
    (0..n).map(|i| w(i.saturating_sub(16).min(n - 33))).collect()
}

/// Displacement in y and x direction. valid: 1 = image, 0 = masked. patches: first row and column (first = 0). n: size of the patches
pub fn analyse(a: &Grid, b: &Grid, valid: &Grid, patches: &[(usize, usize)], n: usize, set: &Settings, card: Option<&mut Card>) -> Result<[Grid; 2], String> {
    let h = a.h;
    let wide = patches.len() < 2 * rayon::current_num_threads();
    let cut = |g: &Grid, (y, x): (usize, usize)| -> Vec<f32> { (x..x + n).flat_map(|j| g.d[j * h + y..j * h + y + n].iter().copied()).collect() };
    let used: Vec<usize> = (0..patches.len()).into_par_iter().filter(|&k| cut(valid, patches[k]).iter().any(|&m| m > 0.0)).collect();
    let images = |k: &usize| [cut(a, patches[*k]), cut(b, patches[*k]), cut(valid, patches[*k])];
    let solved: Vec<[Vec<f32>; 2]> = if let Some(card) = card {
        let mut all = Vec::new();
        for some in used.chunks(card.flow_patches(n)?) {
            all.extend(solve_patches(some.par_iter().map(images).collect(), n, set, wide, Some(card))?);
        }
        all
    } else {
        let all: Result<Vec<_>, String> = used.par_iter().with_max_len(1).map(|k| Ok(solve_patches(vec![images(k)], n, set, wide, None)?.remove(0))).collect();
        all?
    };
    let mut results: Vec<Option<[Vec<f32>; 2]>> = vec![None; patches.len()];
    used.iter().zip(solved).for_each(|(&k, s)| results[k] = Some(s));
    // weighted mean of the patches
    let w = nuttall(n);
    let mut out = [(); 2].map(|_| Grid { h, w: a.w, d: vec![0.0; a.d.len()] });
    let mut total = vec![0.0f32; a.d.len()];
    for (&(y, x), result) in patches.iter().zip(&results) {
        for j in 0..n {
            let r = (x + j) * h + y..(x + j) * h + y + n;
            for (total, wy) in total[r.clone()].iter_mut().zip(&w) {
                *total += wy * w[j];
            }
            for (out, v) in out.iter_mut().zip(result.iter().flatten()) {
                for ((out, v), wy) in out.d[r.clone()].iter_mut().zip(&v[j * n..]).zip(&w) {
                    *out += v * wy * w[j];
                }
            }
        }
    }
    for out in &mut out {
        out.d.iter_mut().zip(&total).filter(|v| *v.1 > 0.0).for_each(|(v, t)| *v /= t);
    }
    Ok(out)
}
