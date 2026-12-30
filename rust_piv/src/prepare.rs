//! Read an image and pre-process it: automatic contrast and local contrast (CLAHE), the PIVlab defaults.
use crate::grid::Grid;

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

/// Contrast: 1 % of the pixels become black, 1 % white (stretchlim + imadjust)
fn auto_contrast(img: &mut Image) {
    let mut count = [0usize; 256];
    for &v in &img.d {
        count[v as usize] += 1;
    }
    let n = img.d.len() as f64;
    let (mut lo, mut hi, mut sum) = (None, None, 0);
    for (v, c) in count.iter().enumerate() {
        sum += c;
        let share = sum as f64 / n;
        if lo.is_none() && share > 0.01 { lo = Some(v) }
        if hi.is_none() && share >= 0.99 { hi = Some(v) }
    }
    let (lo, hi) = (lo.unwrap_or(0) as f64, hi.unwrap_or(255) as f64);
    if hi <= lo {
        return;
    }
    let table: Vec<u8> = (0..256).map(|v| ((v as f64 - lo) / (hi - lo) * 255.0).round().clamp(0.0, 255.0) as u8).collect();
    for v in img.d.iter_mut() {
        *v = table[*v as usize];
    }
}

/// Contrast limited adaptive histogram equalization (Zuiderveld 1994), 256 grey levels
fn clahe(img: &Image, tile: usize, limit: f64) -> Image {
    // number of tiles, size of a tile (even), margin before the image
    let split = |n: usize| {
        let tiles = ((n as f64 / tile as f64).round() as usize).max(2);
        let mut size = n.div_ceil(tiles);
        size += size % 2;
        (tiles, size, (tiles * size - n) / 2)
    };
    let ((ty, sy, my), (tx, sx, mx)) = (split(img.h), split(img.w));
    let mirror = |i: usize, margin: usize, n: usize| {
        let k = i as isize - margin as isize;
        (if k < 0 { -k - 1 } else if k >= n as isize { 2 * n as isize - 1 - k } else { k }) as usize
    };
    let area = (sy * sx) as f64;
    let least = (area / 256.0).ceil();
    let clip = (least + (limit * (area - least)).round()) as u32;
    let mut maps = vec![[0.0f32; 256]; ty * tx];
    for t in 0..ty * tx {
        let (cy, cx) = (t % ty, t / ty);
        let mut hist = [0u32; 256];
        for x in cx * sx..(cx + 1) * sx {
            let col = &img.d[mirror(x, mx, img.w) * img.h..][..img.h];
            for y in cy * sy..(cy + 1) * sy {
                hist[col[mirror(y, my, img.h)] as usize] += 1;
            }
        }
        // cut the peaks, distribute the rest over the other grey levels
        let mut excess: u32 = hist.iter().map(|&c| c.saturating_sub(clip)).sum();
        let share = excess / 256;
        for c in hist.iter_mut() {
            let add = if *c >= clip { 0 } else { share.min(clip - *c) };
            *c = (*c).min(clip) + add;
            excess -= add;
        }
        while excess > 0 {
            let step = (256 / excess as usize).max(1);
            let before = excess;
            for c in hist.iter_mut().step_by(step) {
                if excess > 0 && *c < clip {
                    *c += 1;
                    excess -= 1;
                }
            }
            if before == excess {
                break;
            }
        }
        let mut sum = 0;
        for (m, c) in maps[t].iter_mut().zip(hist) {
            sum += c;
            *m = (sum as f64 * 255.0 / area).min(255.0).round() as f32;
        }
    }
    // every pixel: mix of the tables of the 4 nearest tiles
    let nearest = |i: usize, size: usize, tiles: usize| {
        let half = size / 2;
        let k = (i + half) / size;
        let (a, b) = (k.max(1) - 1, k.min(tiles - 1));
        // the outer half tiles have only one table
        let t = if k == 0 || k == tiles { 0.0 } else { ((i + half) % size) as f32 / size as f32 };
        (a, b, t)
    };
    let mut out = vec![0u8; img.h * img.w];
    let rows: Vec<(usize, usize, f32)> = (0..img.h).map(|y| nearest(y + my, sy, ty)).collect();
    for x in 0..img.w {
        let (xa, xb, tx) = nearest(x + mx, sx, tx);
        let from = &img.d[x * img.h..(x + 1) * img.h];
        let to = &mut out[x * img.h..(x + 1) * img.h];
        for ((o, &v), &(ya, yb, t)) in to.iter_mut().zip(from).zip(&rows) {
            let v = v as usize;
            let up = maps[ya + xa * ty][v] * (1.0 - tx) + maps[ya + xb * ty][v] * tx;
            let down = maps[yb + xa * ty][v] * (1.0 - tx) + maps[yb + xb * ty][v] * tx;
            *o = (up * (1.0 - t) + down * t + 0.5) as u8;
        }
    }
    Image { h: img.h, w: img.w, d: out }
}

/// piv.prepare_image with PIVlab's default settings
pub fn prepare(path: &str) -> Grid {
    prepare_image(read_bmp(path))
}

pub fn prepare_image(mut img: Image) -> Grid {
    auto_contrast(&mut img);
    let img = clahe(&img, 64, 0.01);
    Grid { h: img.h, w: img.w, d: img.d.iter().map(|&v| v as f32 / 255.0).collect() }
}
