//! Speed for a series of images: several image pairs at the same time, one processor core per pair.
//! With the graphics card, the cores read and pre-process the images while the card calculates.
use crate::{gpu::Card, piv, prepare::prepare};
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
use std::time::Instant;

pub fn measure(dir: &str, set: &piv::Settings, workers: usize, on_card: bool, pairs: usize) -> f64 {
    let next = AtomicUsize::new(0);
    let ready = std::sync::Barrier::new(workers + 1);
    let mut start = Instant::now();
    std::thread::scope(|s| {
        let mut running = Vec::new();
        for _ in 0..workers {
            running.push(s.spawn(|| {
                // the calculations of this pair stay on this core
                let one = rayon::ThreadPoolBuilder::new().num_threads(1).build().unwrap();
                let mut card = if on_card { Card::new(None).ok() } else { None };
                one.install(|| {
                    let work = |i: usize, card: &mut Option<Card>| {
                        let n = i % 5 + 1;
                        let a = prepare(&format!("{dir}jet{n}A.bmp"));
                        let b = prepare(&format!("{dir}jet{n}B.bmp"));
                        std::hint::black_box(piv::analyse(&a, &b, None, set, card.as_mut()).unwrap());
                    };
                    work(0, &mut card); // warm up
                    ready.wait();
                    loop {
                        let i = next.fetch_add(1, Relaxed);
                        if i >= pairs { break }
                        work(i, &mut card);
                    }
                });
            }));
        }
        ready.wait();
        start = Instant::now();
    });
    start.elapsed().as_secs_f64()
}
