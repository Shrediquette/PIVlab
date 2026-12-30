//! stereo.rectify_map: an image at the positions of a map
use crate::piv::cubic;
use crate::prepare::Pixel;
use rayon::prelude::*;

/// interp2 with cubic interpolation, result 0..65535. x, y: positions, the first pixel is 1. Outside of the image: 0
pub fn rectify<T: Pixel>(img: &[T], h: usize, w: usize, x: &[f32], y: &[f32], out: &mut [u16]) {
    let scale = (65535 / T::TOP) as f32;
    // one more pixel on every side, as interp2: extrapolated
    let hh = h + 2;
    let mut a = vec![0.0f32; hh * (w + 2)];
    a[hh..hh * (w + 1)].par_chunks_mut(hh).enumerate().for_each(|(c, to)| {
        let s = &img[c * h..][..h];
        for (t, s) in to[1..=h].iter_mut().zip(s) {
            *t = s.index() as f32 * scale;
        }
        to[0] = 3.0 * to[1] - 3.0 * to[2] + to[3];
        to[h + 1] = 3.0 * to[h] - 3.0 * to[h - 1] + to[h - 2];
    });
    for r in 0..hh {
        a[r] = 3.0 * a[r + hh] - 3.0 * a[r + 2 * hh] + a[r + 3 * hh];
        a[r + (w + 1) * hh] = 3.0 * a[r + w * hh] - 3.0 * a[r + (w - 1) * hh] + a[r + (w - 2) * hh];
    }
    let a = &a[..];
    out.par_chunks_mut(65536).zip(x.par_chunks(65536)).zip(y.par_chunks(65536)).for_each(|((o, x), y)| {
        for ((o, &x), &y) in o.iter_mut().zip(x).zip(y) {
            if !(x >= 1.0 && y >= 1.0 && x <= w as f32 && y <= h as f32) {
                *o = 0;
                continue;
            }
            let (bx, by) = ((x as usize).min(w - 1), (y as usize).min(h - 1));
            let (wx, wy) = (cubic(x - bx as f32), cubic(y - by as f32));
            let p = &a[(bx - 1) * hh + by - 1..][..3 * hh + 4];
            let mut s = [0.0f32; 4];
            for i in 0..4 {
                let c: &[f32; 4] = p[i * hh..i * hh + 4].try_into().unwrap();
                for j in 0..4 {
                    s[j] += wx[i] * c[j];
                }
            }
            let v = s[0] * wy[0] + s[1] * wy[1] + s[2] * wy[2] + s[3] * wy[3];
            *o = (v + 0.5).clamp(0.0, 65535.0) as u16;
        }
    });
}
