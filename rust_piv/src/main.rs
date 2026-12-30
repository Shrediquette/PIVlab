//! Compare the Rust version with the MATLAB reference (matlab_reference.m) and measure the time.
//! cargo run --release            comparison + time of one image pair
//! cargo run --release series     time of a series of images
use rust_piv::{gpu, grid::read_raw, grid::Grid, piv, prepare, series};
use std::time::Instant;

fn compare(name: &str, pairs: &[(&Grid, &Grid)]) {
    let mut d: Vec<f32> = Vec::new();
    let (mut only_one, mut total) = (0, 0);
    for (a, b) in pairs {
        assert!(a.h == b.h && a.w == b.w, "{name}: size {} x {} instead of {} x {}", a.h, a.w, b.h, b.w);
        for (p, q) in a.d.iter().zip(&b.d) {
            total += 1;
            match (p.is_nan(), q.is_nan()) {
                (false, false) => d.push((p - q).abs()),
                (true, true) => {}
                _ => only_one += 1,
            }
        }
    }
    d.sort_by(f32::total_cmp);
    let q = |f: f64| d[((d.len() - 1) as f64 * f) as usize];
    let over = |t: f32| d.iter().filter(|&&v| v > t).count() as f64 / d.len() as f64 * 100.0;
    println!("  {name:4} median {:.1e}  99 %: {:.1e}  max {:.1e}   > 0.01: {:.3} %  > 0.1: {:.3} %   NaN in one only: {only_one} of {total}",
        q(0.5), q(0.99), q(1.0), over(0.01), over(0.1));
}

/// Read + pre-process + analyse a series, as pivlab.analyze(..., Parallel=true)
fn series_times(dir: &str) {
    for file in ["jet1A", "jet2B", "jet5A"] {
        let own = prepare::prepare(&format!("{dir}{file}.bmp"));
        let reference = read_raw(&format!("{dir}{file}_prep.bin")).remove(0);
        let d: Vec<f32> = own.d.iter().zip(&reference.d).map(|(a, b)| ((a - b) * 255.0).abs()).collect();
        println!("pre-processing {file}: difference to MATLAB mean {:.3}, max {:.0} grey values of 255",
            d.iter().sum::<f32>() / d.len() as f32, d.iter().copied().fold(0.0, f32::max));
    }
    let set = piv::Settings::new(vec![64, 32, 16], 32);
    let mut gpu = gpu::Card::new(None).ok();
    for card in [false, true] {
        println!("Whole chain, difference to PIVlab, {}", if card { "graphics card" } else { "processor" });
        let own: Vec<piv::Output> = (1..=5).map(|n| {
            let (a, b) = (prepare::prepare(&format!("{dir}jet{n}A.bmp")), prepare::prepare(&format!("{dir}jet{n}B.bmp")));
            piv::analyse(&a, &b, None, &set, if card { gpu.as_mut() } else { None }).unwrap()
        }).collect();
        let reference: Vec<Vec<Grid>> = (1..=5).map(|n| {
            let mut r = read_raw(&format!("{dir}ref_series_jet{n}.bin"));
            r[1].d.iter_mut().for_each(|v| *v = -*v); // the PIVlab command line counts y upwards
            r
        }).collect();
        compare("u", &own.iter().zip(&reference).map(|(o, r)| (&o.layers[2], &r[0])).collect::<Vec<_>>());
        compare("v", &own.iter().zip(&reference).map(|(o, r)| (&o.layers[3], &r[1])).collect::<Vec<_>>());
    }
    for (card, workers, pairs) in [(false, 1, 40), (false, 8, 400), (false, 16, 800), (false, 24, 800), (false, 32, 800),
        (true, 1, 200), (true, 2, 400), (true, 4, 800), (true, 8, 800), (true, 16, 800), (true, 24, 800)] {
        let t: Vec<f64> = (0..2).map(|_| series::measure(dir, &set, workers, card, pairs)).collect();
        println!("Rust series, {}, {workers} workers: {:.1} and {:.1} pairs/s", if card { "graphics card" } else { "processor" }, pairs as f64 / t[0], pairs as f64 / t[1]);
    }
}

fn main() {
    let dir = concat!(env!("CARGO_MANIFEST_DIR"), "/data/");
    if std::env::args().any(|a| a == "series") {
        return series_times(dir);
    }
    let images: Vec<(Grid, Grid)> = (1..=5)
        .map(|n| (read_raw(&format!("{dir}jet{n}A.bin")).remove(0), read_raw(&format!("{dir}jet{n}B.bin")).remove(0)))
        .collect();
    for (r, ia) in [(5, 16), (10, 32)] {
        let reference = read_raw(&format!("{dir}disk{r}.bin")).remove(0);
        let own = piv::disk(ia, r);
        let worst = (0..=2 * r).flat_map(|x| (0..=2 * r).map(move |y| (y, x)))
            .map(|(y, x)| (reference.at(y, x) - own[ia / 2 - r + y + (ia / 2 - r + x) * ia]).abs()).fold(0.0, f32::max);
        println!("disk {r}: largest difference {worst:.1e}");
    }
    let settings = |passes: usize, spline| piv::Settings { spline_last: spline, ..piv::Settings::new(vec![64, 32, 16][..passes].to_vec(), 32) };
    let mut card = gpu::Card::new(None).ok();
    println!("Graphics card: {}", card.as_ref().map_or("none", |g| &g.info.name));
    for device in ["processor", "graphics card"] {
    if device == "graphics card" && card.is_none() { continue }
    for (passes, spline) in [(1, false), (2, false), (2, true), (3, false), (3, true)] {
        let mode = if spline { "spline" } else { "linear" };
        println!("Difference to MATLAB (processor), Rust on the {device}, {passes} pass(es), {mode}, 5 image pairs");
        let own: Vec<piv::Output> = images.iter().map(|(a, b)| piv::analyse(a, b, None, &settings(passes, spline), if device == "processor" { None } else { card.as_mut() }).unwrap()).collect();
        let reference: Vec<Vec<Grid>> = (1..=5).map(|n| read_raw(&format!("{dir}ref_{mode}_p{passes}_jet{n}.bin"))).collect();
        // layer of piv::Output and of the reference
        for (name, k, r) in [("x", 0, 0), ("y", 1, 1), ("u", 2, 2), ("v", 3, 3), ("corr", 5, 4), ("u2", 6, 5), ("v2", 7, 6)] {
            let pairs: Vec<(&Grid, &Grid)> = own.iter().zip(&reference).map(|(o, f)| (&o.layers[k], &f[r])).collect();
            compare(name, &pairs);
        }
    }
    }
    let all = std::thread::available_parallelism().unwrap().get();
    for threads in [1, 8, 24, all] {
        let pool = rayon::ThreadPoolBuilder::new().num_threads(threads).build().unwrap();
        for spline in [false, true] {
            let mut t: Vec<f64> = pool.install(|| {
                (0..55).map(|k| {
                    let (a, b) = &images[k % 5];
                    let start = Instant::now();
                    std::hint::black_box(piv::analyse(a, b, None, &settings(3, spline), None).unwrap());
                    start.elapsed().as_secs_f64() * 1000.0
                }).skip(5).collect()
            });
            t.sort_by(f64::total_cmp);
            println!("Rust, {threads} threads, {}: median {:.1} ms, fastest {:.1} ms", if spline { "spline" } else { "linear" }, t[t.len() / 2], t[0]);
        }
    }
    if let Some(g) = card.as_mut() {
        for spline in [false, true] {
            let mut t: Vec<f64> = (0..105).map(|k| {
                let (a, b) = &images[k % 5];
                let start = Instant::now();
                std::hint::black_box(piv::analyse(a, b, None, &settings(3, spline), Some(&mut *g)).unwrap());
                start.elapsed().as_secs_f64() * 1000.0
            }).skip(5).collect();
            t.sort_by(f64::total_cmp);
            println!("Rust, graphics card, {}: median {:.1} ms, fastest {:.1} ms", if spline { "spline" } else { "linear" }, t[t.len() / 2], t[0]);
        }
    }
}
