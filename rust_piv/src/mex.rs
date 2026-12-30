//! MATLAB interface. Help: piv_rust.m
//! result = piv_rust_mex(image1, image2, windows, step, spline, gpu, threads, prepare)
//!   image1, image2   h x w x number of pairs
//!   result           single, ny x nx x 7 (x, y, u, v, correlation, u2, v2) x number of pairs
use crate::{gpu::Gpu, grid::Grid, piv, prepare};
use std::collections::HashMap;
use std::ffi::{c_int, c_void};
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
use std::sync::{Arc, Mutex};

use crate::matlab::*;

// kept between the calls: starting threads and the graphics card takes time
static CARDS: Mutex<Vec<Gpu>> = Mutex::new(Vec::new());
static POOLS: Mutex<Option<HashMap<usize, Arc<rayon::ThreadPool>>>> = Mutex::new(None);

enum Pixels<'a> {
    Byte(&'a [u8]),
    Word(&'a [u16]),
    Single(&'a [f32]),
    Double(&'a [f64]),
}

struct Stack<'a> {
    h: usize,
    w: usize,
    n: usize,
    d: Pixels<'a>,
}

impl Stack<'_> {
    unsafe fn new(a: *const c_void) -> Result<Self, String> {
        if mxIsComplex(a) || mxIsSparse(a) {
            return Err("The images must be normal, real arrays.".into());
        }
        let dims = std::slice::from_raw_parts(mxGetDimensions_730(a), mxGetNumberOfDimensions_730(a));
        let (h, w, n) = (dims[0], dims[1], dims[2..].iter().product::<usize>());
        let len = h * w * n;
        if len == 0 {
            return Err("The images are empty.".into());
        }
        let p = mxGetData(a);
        let d = match mxGetClassID(a) {
            UINT8 => Pixels::Byte(std::slice::from_raw_parts(p.cast(), len)),
            UINT16 => Pixels::Word(std::slice::from_raw_parts(p.cast(), len)),
            SINGLE => Pixels::Single(std::slice::from_raw_parts(p.cast(), len)),
            DOUBLE => Pixels::Double(std::slice::from_raw_parts(p.cast(), len)),
            _ => return Err("The images must be uint8, uint16, single or double.".into()),
        };
        Ok(Stack { h, w, n, d })
    }

    fn image(&self, i: usize, prepared: bool) -> Grid {
        let (h, w) = (self.h, self.w);
        let part = i * h * w..(i + 1) * h * w;
        let d = match self.d {
            Pixels::Byte(d) if prepared => return prepare::prepare_image(prepare::Image { h, w, d: d[part].to_vec() }),
            Pixels::Byte(d) => d[part].iter().map(|&v| v as f32 / 255.0).collect(),
            Pixels::Word(d) => d[part].iter().map(|&v| v as f32 / 65535.0).collect(),
            Pixels::Single(d) => d[part].to_vec(),
            Pixels::Double(d) => d[part].iter().map(|&v| v as f32).collect(),
        };
        Grid { h, w, d }
    }
}

unsafe fn run(n_in: c_int, input: *const *const c_void) -> Result<Array, String> {
    if n_in != 8 {
        return Err("8 inputs are needed, see piv_rust.m".into());
    }
    let input = std::slice::from_raw_parts(input, 8);
    let (a, b) = (Stack::new(input[0])?, Stack::new(input[1])?);
    if (a.h, a.w, a.n) != (b.h, b.w, b.n) {
        return Err("Image 1 and image 2 must have the same size.".into());
    }
    if mxGetClassID(input[2]) != DOUBLE || mxIsSparse(input[2]) || mxIsComplex(input[2]) {
        return Err("The window sizes must be double.".into());
    }
    let count = mxGetNumberOfElements(input[2]);
    if !(1..=4).contains(&count) {
        return Err("1 to 4 window sizes are needed.".into());
    }
    let sizes = std::slice::from_raw_parts(mxGetData(input[2]) as *const f64, count);
    let on_card = number(input[5])? != 0.0;
    let largest = if on_card { 64.0 } else { 128.0 };
    let windows: Vec<usize> = sizes.iter().map(|&v| if (8.0..=largest).contains(&v) { v as usize } else { 0 }).collect();
    if windows.iter().zip(sizes).any(|(&w, &v)| w as f64 != v || !w.is_power_of_two()) || windows.iter().any(|&w| w > windows[0]) {
        return Err(format!("The window sizes must be 8, 16, 32 ... {largest}, the first one is the largest."));
    }
    let step = number(input[3])?;
    if !(1.0..=windows[0] as f64).contains(&step) || step.fract() != 0.0 {
        return Err("The step must be a whole number between 1 and the window size.".into());
    }
    let step = step as usize;
    if a.h.min(a.w) < windows[0] + step {
        return Err("The images are too small for this window size.".into());
    }
    let spline = number(input[4])? != 0.0;
    let threads = number(input[6])?;
    if !(1.0..=256.0).contains(&threads) {
        return Err("The number of threads must be between 1 and 256.".into());
    }
    let threads = threads as usize;
    let prepared = number(input[7])? != 0.0;
    if prepared && !matches!((&a.d, &b.d), (Pixels::Byte(_), Pixels::Byte(_))) {
        return Err("The pre-processing needs uint8 images.".into());
    }

    let l = {
        let mut l = piv::layout(windows[0], step, a.h + windows[0], a.w + windows[0], windows[0] / 2);
        if count > 1 {
            let ia = windows[count - 1];
            l = piv::layout(ia, ia / 2, a.h + windows[0], a.w + windows[0], windows[0] / 2);
        }
        l
    };
    let set = piv::Settings { windows, step, spline_last: spline };
    let size = l.ny * l.nx * 7;
    let dims = [l.ny, l.nx, 7, a.n];
    let result = mxCreateNumericArray_730(4, dims.as_ptr(), SINGLE, 0);
    let all = std::slice::from_raw_parts_mut(mxGetData(result) as *mut f32, size * a.n);

    let analyse = |i: usize, card: &mut Option<Gpu>, out: &mut [f32]| {
        let (p, q) = rayon::join(|| a.image(i, prepared), || b.image(i, prepared));
        let r = piv::analyse(&p, &q, &set, card.as_mut());
        for (o, g) in out.chunks_exact_mut(size / 7).zip([&r.x, &r.y, &r.u, &r.v, &r.corr, &r.u2, &r.v2]) {
            o.copy_from_slice(&g.d);
        }
    };
    let take_card = || -> Result<Option<Gpu>, String> {
        if !on_card {
            return Ok(None);
        }
        let kept = CARDS.lock().unwrap_or_else(|e| e.into_inner()).pop();
        kept.or_else(Gpu::new).map(Some).ok_or("No graphics card with Vulkan found.".into())
    };
    let give_back = |card: Option<Gpu>| CARDS.lock().unwrap_or_else(|e| e.into_inner()).extend(card);
    if a.n == 1 {
        // one pair: all threads calculate parts of it
        let pool = {
            let mut pools = POOLS.lock().unwrap_or_else(|e| e.into_inner());
            let pools = pools.get_or_insert_with(HashMap::new);
            if !pools.contains_key(&threads) {
                pools.insert(threads, Arc::new(rayon::ThreadPoolBuilder::new().num_threads(threads).build().map_err(|e| e.to_string())?));
            }
            pools[&threads].clone()
        };
        let mut card = take_card()?;
        pool.install(|| analyse(0, &mut card, all));
        give_back(card);
    } else {
        // several pairs: every thread calculates its own pairs
        let next = AtomicUsize::new(0);
        let parts: Vec<Mutex<&mut [f32]>> = all.chunks_exact_mut(size).map(Mutex::new).collect();
        std::thread::scope(|s| {
            let running: Vec<_> = (0..threads.min(a.n)).map(|_| s.spawn(|| -> Result<(), String> {
                let one = rayon::ThreadPoolBuilder::new().num_threads(1).build().map_err(|e| e.to_string())?;
                let mut card = take_card()?;
                one.install(|| loop {
                    let i = next.fetch_add(1, Relaxed);
                    if i >= parts.len() { break }
                    analyse(i, &mut card, &mut parts[i].lock().unwrap());
                });
                give_back(card);
                Ok(())
            })).collect();
            running.into_iter().map(|r| r.join().map_err(|_| "The calculation failed.".to_string())?).collect::<Result<(), String>>()
        })?;
    }
    Ok(result)
}

/// Called by MATLAB
#[no_mangle]
pub unsafe extern "C-unwind" fn mexFunction(_n_out: c_int, output: *mut Array, n_in: c_int, input: *const *const c_void) {
    match guarded(|| unsafe { run(n_in, input) }) {
        Ok(a) => *output = a,
        Err(text) => stop(text, c"piv_rust:error"),
    }
}
