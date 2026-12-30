//! Pre-processing: automatic contrast and local contrast (CLAHE), the PIVlab defaults.
use crate::grid::Grid;
use rayon::prelude::*;

/// 8 bit image, column by column
pub struct Image {
    pub h: usize,
    pub w: usize,
    pub d: Vec<u8>,
}

/// Uncompressed 8 bit grey BMP
pub fn read_bmp(path: &str) -> Image {
    let b = std::fs::read(path).unwrap_or_else(|e| panic!("{path}: {e}"));
    let n = |o: usize| i32::from_le_bytes(b[o..o + 4].try_into().unwrap()) as usize;
    let (start, w, h) = (n(10), n(18), n(22));
    assert_eq!((b[28], n(30)), (8, 0), "{path}: not an uncompressed 8 bit image");
    let line = w.div_ceil(4) * 4;
    let mut d = vec![0u8; h * w];
    const B: usize = 32;
    for y0 in (0..h).step_by(B) {
        for x0 in (0..w).step_by(B) {
            for y in y0..(y0 + B).min(h) {
                let row = &b[start + (h - 1 - y) * line..][..w]; // the lowest line comes first
                for x in x0..(x0 + B).min(w) {
                    d[y + x * h] = row[x];
                }
            }
        }
    }
    Image { h, w, d }
}

/// Grey value of an image: u8 or u16
pub trait Pixel: Copy + Send + Sync + Default {
    const TOP: usize;
    fn index(self) -> usize;
    fn new(v: i32) -> Self;
}
impl Pixel for u8 {
    const TOP: usize = 255;
    fn index(self) -> usize { self as usize }
    fn new(v: i32) -> u8 { v as u8 }
}
impl Pixel for u16 {
    const TOP: usize = 65535;
    fn index(self) -> usize { self as usize }
    fn new(v: i32) -> u16 { v as u16 }
}

/// stretchlim: with these limits, 1 % of the pixels become black and 1 % white (0..1)
pub fn limits<T: Pixel>(img: &[T]) -> [f64; 2] {
    let count = img.par_chunks(img.len().div_ceil(rayon::current_num_threads())).map(|part| {
        let mut count = vec![[0u32; 4]; T::TOP + 1]; // 4 numbers: neighbouring pixels often have the same value, waiting costs time
        let four = part.chunks_exact(4);
        for v in four.remainder() {
            count[v.index()][0] += 1;
        }
        for v in four {
            for k in 0..4 {
                count[v[k].index()][k] += 1;
            }
        }
        count.iter().map(|c| c.iter().map(|&c| c as u64).sum()).collect::<Vec<u64>>()
    }).reduce(|| vec![0; T::TOP + 1], |a, b| a.iter().zip(&b).map(|(a, b)| a + b).collect());
    let (mut lo, mut hi, mut sum) = (None, None, 0);
    for (v, c) in count.iter().enumerate() {
        sum += c;
        let share = sum as f64 / img.len() as f64;
        if lo.is_none() && share > 0.01 { lo = Some(v) }
        if hi.is_none() && share >= 0.99 { hi = Some(v) }
    }
    let (lo, hi) = (lo.unwrap_or(0), hi.unwrap_or(T::TOP));
    if lo == hi { [0.0, 1.0] } else { [lo as f64 / T::TOP as f64, hi as f64 / T::TOP as f64] }
}

/// imadjust with the limits lo and hi (0..1), then adapthisteq (limit 0.01, 256 bins, full range) with tiles of about
/// tile x tile pixels: exactly the same grey values as in MATLAB. false: not possible (e.g. the image is too small)
pub fn contrast_clahe<T: Pixel>(img: &[T], h: usize, w: usize, [lo, hi]: [f64; 2], tile: f64, out: &mut [T]) -> bool {
    let tiles = |n: usize| ((n as f64 / tile).round() as usize).max(2);
    if !(tile > 0.0 && lo >= 0.0 && lo < hi && hi <= 1.0) || tiles(h) > h || tiles(w) > w || h.max(w) > 65000 {
        return false;
    }
    let top = T::TOP as f64;
    // grey value -> bin of the histogram. adapthisteq uses only the bin
    let bin: Vec<u8> = (0..=T::TOP).map(|v| {
        let x = ((v as f64 / top).clamp(lo, hi) - lo) / (hi - lo);
        ((x * top + 0.5).floor() * 255.0 / top + 0.5).floor() as u8
    }).collect();
    // number of tiles, size of a tile (even), margin before the image
    let split = |n: usize| {
        let tiles = tiles(n);
        let mut size = n.div_ceil(tiles);
        size += size % 2;
        (tiles, size, (tiles * size - n) / 2)
    };
    let ((ty, sy, my), (tx, sx, mx)) = (split(h), split(w));
    let mirror = |i: usize, margin: usize, n: usize| {
        let k = i as isize - margin as isize;
        (if k < 0 { -k - 1 } else if k >= n as isize { 2 * n as isize - 1 - k } else { k }) as usize
    };
    let area = (sy * sx) as f64;
    let least = (area / 256.0).ceil();
    let clip = (least + (0.01 * (area - least)).round()) as i64;
    let rows: Vec<usize> = (0..ty * sy).map(|y| mirror(y, my, h)).collect();
    let mut maps = vec![[0i32; 256]; ty * tx];
    maps.par_chunks_mut(ty).enumerate().for_each(|(cx, maps)| {
        let mut hist = vec![[[0u32; 256]; 2]; ty];
        for x in cx * sx..(cx + 1) * sx {
            let col = &img[mirror(x, mx, w) * h..][..h];
            for (cy, hist) in hist.iter_mut().enumerate() {
                let r = &rows[cy * sy..(cy + 1) * sy];
                if r[sy - 1] == r[0] + sy - 1 {
                    for p in col[r[0]..r[0] + sy].chunks_exact(2) {
                        hist[0][bin[p[0].index()] as usize] += 1;
                        hist[1][bin[p[1].index()] as usize] += 1;
                    }
                } else {
                    for &y in r { hist[0][bin[col[y].index()] as usize] += 1 }
                }
            }
        }
        for (map, hist) in maps.iter_mut().zip(hist) {
            // cut the peaks, distribute the rest over the other bins
            let mut c: Vec<i64> = (0..256).map(|k| (hist[0][k] + hist[1][k]) as i64).collect();
            let mut excess: i64 = c.iter().map(|&c| (c - clip).max(0)).sum();
            let add = excess / 256;
            let upper = clip - add;
            for c in c.iter_mut() {
                if *c > clip { *c = clip }
                else if *c > upper { excess -= clip - *c; *c = clip }
                else { excess -= add; *c += add }
            }
            let mut k = 0;
            while excess != 0 {
                let step = (256 / excess).max(1) as usize;
                for m in (k..256).step_by(step) {
                    if c[m] < clip { c[m] += 1; excess -= 1; if excess == 0 { break } }
                }
                k = (k + 1) % 256;
            }
            let (mut sum, scale) = (0, top / area);
            for (m, c) in map.iter_mut().zip(&c) {
                sum += c;
                *m = ((sum as f64 * scale).min(top) / top * top + 0.5).floor() as i32;
            }
        }
    });
    // every pixel: mix of the tables of the 4 nearest tiles
    // tiles before and after, position between them, their distance in the block, its size
    let block = |i: usize, size: usize, tiles: usize| {
        let half = size / 2;
        let k = (i + half) / size;
        if k == 0 { (0, 0, i, half) } else if k == tiles { (tiles - 1, tiles - 1, (i + half) % size, half) } else { (k - 1, k, (i + half) % size, size) }
    };
    let maps = &maps;
    out.par_chunks_mut(h).zip(img.par_chunks(h)).enumerate().with_min_len(16).for_each(|(x, (out, col))| {
        let (xa, xb, cx, nx) = block(x + mx, sx, tx);
        let (cx, rx) = (cx as i32, (nx - cx) as i32);
        let mix = |t: usize| -> [i32; 256] {
            let (a, b) = (&maps[t + xa * ty], &maps[t + xb * ty]);
            std::array::from_fn(|k| rx * a[k] + cx * b[k])
        };
        let mut y = 0;
        let mut upper = (0, mix(0));
        while y < h {
            let (ya, yb, cy, ny) = block(y + my, sy, ty);
            let end = (y + ny - cy).min(h);
            if upper.0 != ya { upper = (ya, mix(ya)) }
            let lower = if yb == ya { upper } else { (yb, mix(yb)) };
            let (u, l) = (&upper.1, &lower.1);
            let norm = (nx * ny) as f64;
            for (k, (o, v)) in out[y..end].iter_mut().zip(&col[y..end]).enumerate() {
                let b = bin[v.index()] as usize;
                let c = (cy + k) as f64;
                *o = T::new(((u[b] as f64 * (ny as f64 - c) + l[b] as f64 * c) / norm + 0.5) as i32);
            }
            y = end;
            upper = lower;
        }
    });
    true
}

/// piv.prepare_image with PIVlab's default settings
pub fn prepare(path: &str) -> Grid {
    prepare_image(read_bmp(path))
}

fn prepare_image(img: Image) -> Grid {
    let mut out = vec![0u8; img.d.len()];
    contrast_clahe(&img.d, img.h, img.w, limits(&img.d), 64.0, &mut out);
    Grid { h: img.h, w: img.w, d: out.iter().map(|&v| v as f32 / 255.0).collect() }
}
