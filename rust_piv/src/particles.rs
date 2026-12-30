//! Simulated images for the examples
use crate::grid::Grid;

/// Particle images with a known displacement (sine waves)
pub fn particles(n: usize, count: usize) -> (Grid, Grid) {
    let mut state = 12345u64;
    let mut random = || {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        (state >> 11) as f64 / (1u64 << 53) as f64
    };
    let (mut a, mut b) = (Grid::new(n, n), Grid::new(n, n));
    for _ in 0..count {
        let (x, y, light) = (random() * n as f64, random() * n as f64, 0.2 + 0.5 * random());
        let (u, v) = (3.3 + 1.2 * (y / 110.0).sin(), -1.7 + 0.8 * (x / 80.0).cos());
        for (g, px, py) in [(&mut a, x - u / 2.0, y - v / 2.0), (&mut b, x + u / 2.0, y + v / 2.0)] {
            for ix in (px as i64 - 3).max(0)..(px as i64 + 5).min(n as i64) {
                for iy in (py as i64 - 3).max(0)..(py as i64 + 5).min(n as i64) {
                    let d = (ix as f64 - px).powi(2) + (iy as f64 - py).powi(2);
                    g.d[iy as usize + ix as usize * n] += (light * (-d / 1.1).exp()) as f32;
                }
            }
        }
    }
    for v in a.d.iter_mut().chain(&mut b.d) {
        *v = ((*v as f64 + 0.03 * random()).min(1.0) * 255.0).round() as f32 / 255.0;
    }
    (a, b)
}
