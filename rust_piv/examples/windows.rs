//! Window sizes on the graphics card: difference to the processor, and time (simulated particles).
//! cargo run --release --example windows [size of the images] [window sizes, e.g. 128/64/32,20/10, or all] [mode: fft, high, extreme or lsm]
use rust_piv::{gpu::Card, grid::Grid, lsm, particles::particles, piv};
use std::time::Instant;

fn main() {
    let n: usize = std::env::args().nth(1).map_or(1600, |a| a.parse().unwrap());
    let mut card = Card::new(None).unwrap();
    let (a, b) = particles(n, n * n / 15);
    println!("{}, {n} x {n} px", card.info.name);
    let mut all: Vec<Vec<usize>> = vec![vec![100, 80, 40, 20], vec![96, 64, 48], vec![64, 32, 16], vec![128], vec![128, 64, 32], vec![256], vec![256, 128, 64], vec![48], vec![24], vec![48, 24, 12], vec![96, 48],
        vec![200, 100], vec![512, 256], vec![746, 256], vec![140, 70], vec![130, 66], vec![150, 90], vec![180, 74]];
    let one_mode = std::env::args().nth(3);
    if let Some(one) = std::env::args().nth(2).filter(|a| a != "all") {
        all = one.split(',').map(|w| w.split('/').map(|n| n.parse().unwrap()).collect()).collect();
    }
    for windows in all {
        let name = format!("{windows:?}").replace(", ", "/").replace(['[', ']'], "");
        for mode in ["fft", "high", "extreme", "lsm"] {
            if one_mode.as_ref().is_some_and(|o| o != mode) { continue }
            if windows[0] * 2 > n || (mode == "lsm" && windows.len() == 1) { continue }
            let step = windows[0] / 2;
            let run = |card: Option<&mut Card>| -> Vec<Grid> {
                if mode == "lsm" {
                    let set = lsm::Settings { windows: windows.clone(), step, mask_auto: false, matching_passes: 2, parts: false };
                    return lsm::analyse(&a, &b, None, &set, card).unwrap().layers.into();
                }
                let mut set = piv::Settings::new(windows.clone(), step);
                set.linear_correlation = mode != "fft";
                set.repeat = mode == "extreme";
                piv::analyse(&a, &b, None, &set, card).unwrap().layers.into()
            };
            let time = |mut card: Option<&mut Card>| {
                let mut r = run(card.as_deref_mut());
                let mut t: Vec<f64> = (0..5).map(|_| {
                    let t = Instant::now();
                    r = run(card.as_deref_mut());
                    t.elapsed().as_secs_f64() * 1e3
                }).collect();
                t.sort_by(f64::total_cmp);
                (r, t[2])
            };
            let (p, tp) = time(None);
            let (g, tg) = time(Some(&mut card));
            let mut d: Vec<f32> = [2, 3].iter().flat_map(|&k| p[k].d.iter().zip(&g[k].d).map(|(p, g)| (p - g).abs()).collect::<Vec<_>>()).collect();
            let nan = d.iter().filter(|d| d.is_nan()).count();
            let nan_both = [2, 3].iter().map(|&k| p[k].d.iter().zip(&g[k].d).filter(|(p, g)| p.is_nan() && g.is_nan()).count()).sum::<usize>();
            d.retain(|d| !d.is_nan());
            d.sort_by(f32::total_cmp);
            let q = |f: f64| d.get(((d.len().max(1) - 1) as f64 * f) as usize).copied().unwrap_or(f32::NAN);
            println!("{name:<14} {mode:<8} processor {tp:7.1} ms, card {tg:7.1} ms ({:4.1} x) | difference median {:.1e}, 99 % {:.1e}, max {:.1e}, only one NaN {}, both {nan_both}",
                tp / tg, q(0.5), q(0.99), q(1.0), nan - nan_both);
        }
    }
}
