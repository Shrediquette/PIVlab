//! Least squares matching: difference between processor and graphics card, and time (simulated particles).
//! cargo run --release --example lsm_card
use rust_piv::{gpu::Card, grid::{read_raw, Grid}, lsm};
use std::time::Instant;

/// Particle images with a known displacement (sine waves)
fn particles(n: usize, count: usize) -> (Grid, Grid) {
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

fn main() {
    // number of the graphics card, without: the one that PIVlab uses
    let index = std::env::args().nth(1).map(|a| a.parse().unwrap());
    let mut card = Card::new(index).unwrap();
    println!("{}, integrated: {}, {:.1} GB, {:.1} GB free", card.info.name, card.info.integrated, card.info.memory as f64 / 1e9, card.info.free as f64 / 1e9);
    let mut images: Vec<(String, Grid, Grid)> = Vec::new();
    for k in 1..=2 {
        let read = |c: &str| read_raw(&format!("data/jet{k}{c}.bin")).remove(0);
        images.push((format!("jet{k}"), read("A"), read("B")));
    }
    for n in [500, 5120] {
        let (a, b) = particles(n, n * n / 15);
        images.push((format!("{n} px"), a, b));
    }
    for (name, a, b) in &images {
        let masked: Vec<bool> = (0..a.d.len()).map(|i| (100..200).contains(&(i % a.h)) && (50..180).contains(&(i / a.h))).collect();
        for (windows, mask) in [(vec![64, 32], false), (vec![64, 32, 16], false), (vec![64, 32, 16], true), (vec![128, 48, 24], false)] {
            if a.h > 5000 && (mask || windows[0] == 128) { continue }
            let set = lsm::Settings { windows, step: 32, mask_auto: false, matching_passes: 2 };
            let m = if mask { Some(&masked[..]) } else { None };
            let time = |card: &mut Option<&mut Card>| {
                let mut r = lsm::analyse(a, b, m, &set, card.as_deref_mut()).unwrap();
                let t: Vec<f64> = (0..3).map(|_| {
                    let t = Instant::now();
                    r = lsm::analyse(a, b, m, &set, card.as_deref_mut()).unwrap();
                    t.elapsed().as_secs_f64() * 1e3
                }).collect();
                (r, t.iter().copied().fold(f64::INFINITY, f64::min))
            };
            let (p, tp) = time(&mut None);
            let (g, tg) = time(&mut Some(&mut card));
            let d = |k: usize| {
                let mut d: Vec<f32> = p.layers[k].d.iter().zip(&g.layers[k].d).filter(|(a, b)| !a.is_nan() && !b.is_nan()).map(|(a, b)| (a - b).abs()).collect();
                d.sort_by(f32::total_cmp);
                d
            };
            let nan = p.layers.iter().zip(&g.layers).map(|(p, g)| p.d.iter().zip(&g.d).filter(|(a, b)| a.is_nan() != b.is_nan()).count().to_string()).collect::<Vec<_>>().join(" ");
            let u = d(2);
            let over = |t: f32| 100.0 * u.iter().filter(|&&v| v > t).count() as f64 / u.len() as f64;
            println!("{name:8} {:?} mask {mask}: processor {tp:.0} ms, card {tg:.0} ms | u median {:.1e} max {:.1e} > 0.01 {:.3} % > 0.1 {:.3} % | r max {:.1e}, error median {:.1e} | NaN {nan}",
                set.windows, u[u.len() / 2], u[u.len() - 1], over(0.01), over(0.1), d(5).last().unwrap(), d(8)[d(8).len() / 2]);
        }
    }
}
