//! MATLAB interface of the Rust algorithms, called by piv_rust.piv_FFTmulti and piv_rust.piv_FFTlsm
//! [ok, card, name, memory] = rust_mex()
//!   ok               1: this processor can run the calculation
//!   card             0: no graphics card, 1: graphics card, 2: only a graphics chip without own memory (slower than the processor)
//!   name, memory     of the graphics card that is used [bytes]
//! bytes = rust_mex('free memory')
//!   memory of the graphics card that no program is using now
//! rust_mex('release')
//!   gives the memory of the graphics card back. The next calculation takes it again
//! [result, discarded] = rust_mex(algorithm, image1, image2, masked, windows, step, options, threads, use_gpu)
//!   algorithm        'fft': piv.rs, 'lsm': lsm.rs
//!   image1, image2   h x w, uint8, uint16, single or double
//!   masked           h x w logical, or []
//!   options          double. fft: [spline, spline_last, linear_correlation, repeat, repeat_last_pass, delta_diff_min,
//!                    mask_auto, limited, gauss_2d], lsm: [mask_auto, matching_passes]
//!   use_gpu          1: graphics card. If it fails, the error has the identifier PIVlab:graphicsCard
//!   result           single, ny x nx x layers, see Output in piv.rs and lsm.rs
//!   discarded        vectors that were discarded after the first pass [%]
//! Live preview (live.rs). The calculation runs in the background, MATLAB goes on:
//! rust_mex('live start', image1, image2, binning, grey, windows, use_gpu)
//!   uint8 or uint16. grey: size of a grey value of an 8 bit image. use_gpu: 1 = graphics card, if it fails: processor
//! [result, card, time] = rust_mex('live result')
//!   result           [] = not ready. ny x nx x 6, see live::calculate
//!   card             1: calculated on the graphics card
//!   time             of the calculation [s]
//! Ensemble correlation (ensemble.rs), one pass:
//! rust_mex('ensemble start', layout, u, v, options, threads, use_gpu)
//!   layout           [window size, step, ny, nx, first row, first column, margin], first pixel of the first window in the image with margin (1 = first)
//!   u, v             displacement of the previous pass, ny x nx, or [] in the first pass
//!   options          [spline, linear_correlation, repeat]
//! rust_mex('ensemble add', image1, image2, valid)                  valid: ny x nx logical, false = masked
//! result = rust_mex('ensemble result', weight, gauss_2d)           ny x nx x 3: u, v, correlation coefficient. weight: single, or []
//! rust_mex('ensemble stop')                                        gives the memory back
//! Optical flow (wofv.rs):
//! result = rust_mex('optical flow', image1, image2, valid, patches, options, threads, use_gpu)
//!   image1, image2   single, 0 ... 1. valid: single, 1 = image, 0 = masked
//!   patches          2 x number of patches: first row and column (1 = first)
//!   options          [patch size, eta, pyramid levels, size of the median filter]
//!   result           h x w x 2: displacement in y and x direction
//! Images (pre-processing). The answer is [] if this image or file is not possible here, then PIVlab uses MATLAB:
//! [lo hi] = rust_mex('limits', image, threads)                     stretchlim, uint8 or uint16
//! image = rust_mex('clahe', image, [lo hi], tile, threads)         imadjust + adapthisteq, uint8 or uint16
//! image = rust_mex('rectify', image, x, y, threads)                stereo.rectify_map, x, y: single, result uint16
//! image = rust_mex('tiff', file name, [first last], threads)       lines first to last, [] = all
use crate::gpu::Card;
use crate::grid::{Grid, Picture, Values};
use crate::matlab::*;
use crate::ensemble::{self, Ensemble};
use crate::{live, lsm, piv, prepare, rectify, tiff, wofv};
use std::collections::HashMap;
use std::ffi::{c_int, c_void};
use std::sync::mpsc::{channel, Receiver, TryRecvError};
use std::sync::{Arc, Mutex};
use std::time::Instant;

const LOGICAL: c_int = 3;
const CHAR: c_int = 4;

// kept between the calls, because starting them takes time: the graphics card with its memory, and the threads
static CARD: Mutex<Option<Card>> = Mutex::new(None);
// start of the error messages of the graphics card
const CARD_ERROR: &str = "Graphics card: ";

/// Answer of the calculation for the live preview: layers, graphics card used, time in s
type LiveResult = Result<(Vec<Grid>, bool, f64), String>;
static LIVE: Mutex<Option<Receiver<LiveResult>>> = Mutex::new(None);
/// Ensemble correlation: the pass that is calculated now, and its threads
static ENSEMBLE: Mutex<Option<(Ensemble, Arc<rayon::ThreadPool>)>> = Mutex::new(None);
static POOLS: Mutex<Option<HashMap<usize, Arc<rayon::ThreadPool>>>> = Mutex::new(None);

/// This file is compiled for processors with AVX2 (x86-64-v3). An older one would end MATLAB with "illegal instruction".
/// is_x86_feature_detected! cannot be used: with this setting, its answer is always "yes".
#[cfg(target_arch = "x86_64")]
fn processor_ok() -> bool {
    use std::arch::x86_64::{__cpuid, __cpuid_count};
    #[allow(unused_unsafe)]
    unsafe {
        let has = |register: u32, bits: &[u32]| bits.iter().all(|b| register >> b & 1 == 1);
        if __cpuid(0).eax < 7 || __cpuid(0x8000_0000).eax < 0x8000_0001 {
            return false;
        }
        // SSE3, SSSE3, FMA, CX16, SSE4.1, SSE4.2, MOVBE, POPCNT, OSXSAVE, AVX, F16C
        if !has(__cpuid(1).ecx, &[0, 9, 12, 13, 19, 20, 22, 23, 27, 28, 29]) {
            return false;
        }
        // BMI1, AVX2, BMI2; LZCNT
        if !has(__cpuid_count(7, 0).ebx, &[3, 5, 8]) || !has(__cpuid(0x8000_0001).ecx, &[5]) {
            return false;
        }
        // does Windows save the large registers?
        let state: u32;
        std::arch::asm!("xgetbv", in("ecx") 0, out("eax") state, out("edx") _);
        state & 6 == 6
    }
}
#[cfg(not(target_arch = "x86_64"))]
fn processor_ok() -> bool {
    true
}

unsafe fn size(a: *const c_void) -> (usize, usize) {
    let dims = std::slice::from_raw_parts(mxGetDimensions_730(a), mxGetNumberOfDimensions_730(a));
    (dims[0], dims[1..].iter().product())
}

unsafe fn picture<'a>(a: *const c_void) -> Result<Picture<'a>, String> {
    if mxIsComplex(a) || mxIsSparse(a) {
        return Err("The images must be normal, real arrays.".into());
    }
    let (h, w) = size(a);
    if h * w == 0 {
        return Err("The images are empty.".into());
    }
    let values = match mxGetClassID(a) {
        UINT8 => Values::U8(values(a)),
        UINT16 => Values::U16(values(a)),
        SINGLE => Values::Single(values(a)),
        DOUBLE => Values::Double(values(a)),
        _ => return Err("The images must be uint8, uint16, single or double.".into()),
    };
    Ok(Picture { h, w, values })
}

/// Do something with the graphics card. After an error (e.g. not enough memory), it is started again the next time
fn with_card<T>(f: impl FnOnce(&mut Card) -> Result<T, String>) -> Result<T, String> {
    let mut place = CARD.lock().unwrap_or_else(|e| e.into_inner());
    let mut card = place.take();
    let result = guarded(|| {
        if card.is_none() {
            card = Some(Card::new(None)?);
        }
        f(card.as_mut().unwrap())
    });
    if result.is_ok() {
        *place = card;
    } else {
        let _ = guarded(|| {
            drop(card);
            Ok(())
        });
    }
    result.map_err(|e| format!("{CARD_ERROR}{e}"))
}

unsafe fn text(a: *const c_void) -> String {
    if mxGetClassID(a) != CHAR {
        return String::new();
    }
    String::from_utf16_lossy(std::slice::from_raw_parts(mxGetData(a) as *const u16, mxGetNumberOfElements(a)))
}

unsafe fn numbers<'a>(a: *const c_void) -> Result<&'a [f64], String> {
    if mxGetClassID(a) != DOUBLE || mxIsSparse(a) || mxIsComplex(a) {
        return Err("The window sizes and the options must be double.".into());
    }
    let n = mxGetNumberOfElements(a);
    Ok(if n == 0 { &[] } else { std::slice::from_raw_parts(mxGetData(a) as *const f64, n) })
}

enum Algorithm {
    Fft(piv::Settings),
    Lsm(lsm::Settings),
}

/// The threads for the calculation
unsafe fn threads(n: *const c_void) -> Result<Arc<rayon::ThreadPool>, String> {
    let n = number(n)?;
    if !(1.0..=256.0).contains(&n) {
        return Err("The number of threads must be between 1 and 256.".into());
    }
    pool(n as usize)
}

fn pool(n: usize) -> Result<Arc<rayon::ThreadPool>, String> {
    let mut pools = POOLS.lock().unwrap_or_else(|e| e.into_inner());
    let pools = pools.get_or_insert_with(HashMap::new);
    if !pools.contains_key(&n) {
        pools.insert(n, Arc::new(rayon::ThreadPoolBuilder::new().num_threads(n).build().map_err(|e| e.to_string())?));
    }
    Ok(pools[&n].clone())
}

unsafe fn values<'a, T>(a: *const c_void) -> &'a [T] {
    let n = mxGetNumberOfElements(a);
    if n == 0 { &[] } else { std::slice::from_raw_parts(mxGetData(a) as *const T, n) }
}

/// New image without values
unsafe fn new_image<'a, T: prepare::Pixel>(h: usize, w: usize) -> (Array, &'a mut [T]) {
    let a = mxCreateUninitNumericArray(2, [h, w].as_ptr(), if T::TOP == 255 { UINT8 } else { UINT16 }, 0);
    (a, std::slice::from_raw_parts_mut(mxGetData(a) as *mut T, h * w))
}

unsafe fn clahe<T: prepare::Pixel>(a: *const c_void, limits: [f64; 2], tile: f64, pool: &rayon::ThreadPool) -> Option<Array> {
    let ((h, w), img) = (size(a), values::<T>(a));
    let (result, out) = new_image::<T>(h, w);
    pool.install(|| prepare::contrast_clahe(img, h, w, limits, tile, out)).then_some(result)
}

unsafe fn rectified<T: prepare::Pixel>(a: *const c_void, x: *const c_void, y: *const c_void, pool: &rayon::ThreadPool) -> Array {
    let ((h, w), (oh, ow)) = (size(a), size(x));
    let (result, out) = new_image::<u16>(oh, ow);
    let (img, x, y) = (values::<T>(a), values(x), values(y));
    pool.install(|| rectify::rectify(img, h, w, x, y, out));
    result
}

unsafe fn lines<T: prepare::Pixel>(from: &[u8], h: usize, w: usize, pool: &rayon::ThreadPool) -> Array {
    let (result, out) = new_image::<T>(h, w);
    pool.install(|| tiff::turn(from, out, h, w));
    result
}

/// Reading and pre-processing of images. None: not possible here
unsafe fn images(name: &str, input: &[*const c_void]) -> Result<Option<Array>, String> {
    let pool = threads(*input.last().unwrap())?;
    if let ("tiff", [file, part, _]) = (name, input) {
        let part = numbers(*part)?;
        let Some(mut t) = tiff::open(&text(*file)) else { return Ok(None) };
        let (first, last) = match *part {
            [] => (1, t.h),
            [first, last] if first >= 1.0 && first <= last && last <= t.h as f64 && first.fract() == 0.0 && last.fract() == 0.0 => (first as usize, last as usize),
            _ => return Ok(None),
        };
        let h = last + 1 - first;
        let Some(bytes) = t.lines(first - 1, h) else { return Ok(None) };
        return Ok(Some(if t.bits == 8 { lines::<u8>(&bytes, h, t.w, &pool) } else { lines::<u16>(&bytes, h, t.w, &pool) }));
    }
    let a = input[0];
    let class = mxGetClassID(a);
    let (h, w) = size(a);
    if !(class == UINT8 || class == UINT16) || mxIsComplex(a) || mxGetNumberOfDimensions_730(a) != 2 || h < 4 || w < 4 {
        return Ok(None);
    }
    match (name, input) {
        ("limits", [_, _]) => {
            let limits = if class == UINT8 { let v = values::<u8>(a); pool.install(|| prepare::limits(v)) } else { let v = values::<u16>(a); pool.install(|| prepare::limits(v)) };
            let result = mxCreateNumericArray_730(2, [2usize, 1].as_ptr(), DOUBLE, 0);
            std::slice::from_raw_parts_mut(mxGetData(result) as *mut f64, 2).copy_from_slice(&limits);
            Ok(Some(result))
        }
        ("clahe", [_, limits, tile, _]) => {
            let &[lo, hi] = numbers(*limits)? else { return Ok(None) };
            let tile = number(*tile)?;
            Ok(if class == UINT8 { clahe::<u8>(a, [lo, hi], tile, &pool) } else { clahe::<u16>(a, [lo, hi], tile, &pool) })
        }
        ("rectify", &[_, x, y, _]) => {
            if mxGetClassID(x) != SINGLE || mxGetClassID(y) != SINGLE || size(x) != size(y) || mxGetNumberOfElements(x) == 0 {
                return Ok(None);
            }
            Ok(Some(if class == UINT8 { rectified::<u8>(a, x, y, &pool) } else { rectified::<u16>(a, x, y, &pool) }))
        }
        _ => Err("Unknown command, or wrong number of inputs.".into()),
    }
}

unsafe fn run(n_in: c_int, input: *const *const c_void) -> Result<(Array, f32), String> {
    if n_in != 9 {
        return Err("9 inputs are needed, see rust_piv/src/mex.rs".into());
    }
    let input = std::slice::from_raw_parts(input, 9);
    let name = text(input[0]);
    let input = &input[1..];
    let pool = threads(input[6])?;
    let (h, w) = size(input[0]);
    if (h, w) != size(input[1]) {
        return Err("Image 1 and image 2 must have the same size.".into());
    }
    let masked = if mxGetNumberOfElements(input[2]) == 0 {
        None
    } else if mxGetClassID(input[2]) != LOGICAL || mxIsSparse(input[2]) || size(input[2]) != (h, w) {
        return Err("The mask must be logical and as large as the images.".into());
    } else {
        let bytes = std::slice::from_raw_parts(mxGetData(input[2]) as *const u8, h * w);
        Some(bytes.iter().map(|&b| b != 0).collect::<Vec<bool>>())
    };
    let sizes = numbers(input[3])?;
    let count = sizes.len();
    if !(1..=4).contains(&count) {
        return Err("1 to 4 window sizes are needed.".into());
    }
    if sizes.iter().any(|&v| !(4.0..=4096.0).contains(&v) || v % 2.0 != 0.0) {
        return Err("The window sizes must be even numbers, at least 4.".into());
    }
    let windows: Vec<usize> = sizes.iter().map(|&v| v as usize).collect();
    let step = number(input[4])?;
    if !(1.0..=4096.0).contains(&step) || step.fract() != 0.0 {
        return Err("The step must be a whole number, at least 1.".into());
    }
    let step = step as usize;
    let largest = *windows.iter().max().unwrap();
    let small = h.min(w);
    let mut too_small = small < largest + if count > 1 { step } else { 0 };
    let options = numbers(input[5])?;
    let algorithm = match (name.as_str(), options) {
        ("fft", &[spline, spline_last, linear, repeat, repeat_last_pass, change, mask_auto, limited, gauss_2d]) => {
            if windows.iter().any(|&w| w > windows[0]) || step > windows[0] {
                return Err("The first window must be the largest one, and the step must not be larger.".into());
            }
            if repeat != 0.0 && linear == 0.0 {
                return Err("The repeated correlation is only possible together with the linear correlation.".into());
            }
            Algorithm::Fft(piv::Settings {
                windows, step,
                spline: spline != 0.0,
                spline_last: spline_last != 0.0,
                linear_correlation: linear != 0.0,
                repeat: repeat != 0.0,
                repeat_last_pass: if repeat_last_pass != 0.0 { Some(change) } else { None },
                mask_auto: mask_auto != 0.0,
                limited: limited != 0.0,
                gauss_2d: gauss_2d != 0.0,
            })
        }
        ("lsm", &[mask_auto, matching_passes]) => {
            too_small |= small < largest + if count > 1 { largest / 2 } else { 0 } || small < 16 || small / step * step < largest + 1;
            if !(1.0..=20.0).contains(&matching_passes) {
                return Err("The number of matching passes must be between 1 and 20.".into());
            }
            Algorithm::Lsm(lsm::Settings { windows, step, mask_auto: mask_auto != 0.0, matching_passes: matching_passes as usize })
        }
        _ => return Err("Unknown algorithm, or wrong number of options.".into()),
    };
    if too_small {
        return Err("The images are too small for this window size.".into());
    }
    let use_gpu = number(input[7])? != 0.0;
    let (a, b) = (picture(input[0])?.grid(), picture(input[1])?.grid());
    let calculate = |card: Option<&mut Card>| -> Result<(Vec<Grid>, f32), String> {
        pool.install(|| match &algorithm {
            Algorithm::Fft(set) => piv::analyse(&a, &b, masked.as_deref(), set, card).map(|r| (r.layers.into(), r.discarded)),
            Algorithm::Lsm(set) => lsm::analyse(&a, &b, masked.as_deref(), set, card).map(|r| (r.layers.into(), r.discarded)),
        })
    };
    let (layers, discarded) = if use_gpu { with_card(|card| calculate(Some(card)))? } else { calculate(None)? };
    Ok((all_layers(&layers), discarded))
}

unsafe fn all_layers(layers: &[Grid]) -> Array {
    let (ny, nx) = (layers[0].h, layers[0].w);
    let dims = [ny, nx, layers.len()];
    let result = mxCreateNumericArray_730(3, dims.as_ptr(), SINGLE, 0);
    let all = std::slice::from_raw_parts_mut(mxGetData(result) as *mut f32, ny * nx * layers.len());
    for (o, g) in all.chunks_exact_mut(ny * nx).zip(layers) {
        o.copy_from_slice(&g.d);
    }
    result
}

/// Copies the images and starts the calculation in the background. No MATLAB function may be called there
unsafe fn live_start(input: &[*const c_void]) -> Result<(), String> {
    if text(input[0]) != "live start" {
        return Err("Unknown command, or wrong number of inputs.".into());
    }
    let start = Instant::now();
    let binning = number(input[3])? as usize;
    let grey = number(input[4])?;
    let windows: Vec<usize> = numbers(input[5])?.iter().map(|&v| v as usize).collect();
    let use_gpu = number(input[6])? != 0.0;
    let (h, w) = size(input[1]);
    if !matches!(windows[..], [32] | [64, 32]) || !(1..=16).contains(&binning) || !(grey > 0.0) || (h, w) != size(input[2]) || h.min(w) / binning < 32 {
        return Err("These images or settings are not possible.".into());
    }
    let pool = pool(std::thread::available_parallelism().map_or(4, |n| n.get()))?;
    let binned = |a: *const c_void| -> Result<Grid, String> {
        if mxIsComplex(a) || mxIsSparse(a) {
            return Err("The images must be normal, real arrays.".into());
        }
        match mxGetClassID(a) {
            UINT8 => { let v = values::<u8>(a); Ok(pool.install(|| live::bin(v, h, w, binning, |v| v as f32))) }
            UINT16 => { let v = values::<u16>(a); Ok(pool.install(|| live::bin(v, h, w, binning, |v| v as f32))) }
            _ => Err("The images must be uint8 or uint16.".into()),
        }
    };
    let (a, b) = (binned(input[1])?, binned(input[2])?);
    let (send, receive) = channel();
    let work = move || {
        let calculate = |card: Option<&mut Card>| pool.install(|| live::calculate(&a, &b, grey, windows.clone(), card));
        let mut result = Err(String::new());
        if use_gpu {
            result = with_card(|card| calculate(Some(card)));
        }
        let on_card = result.is_ok();
        if !on_card {
            result = guarded(|| calculate(None));
        }
        let _ = send.send(result.map(|r| (r, on_card, start.elapsed().as_secs_f64())));
    };
    std::thread::Builder::new().spawn(work).map_err(|e| e.to_string())?;
    // an older calculation that is still running: its result is not needed any more
    *LIVE.lock().unwrap_or_else(|e| e.into_inner()) = Some(receive);
    Ok(())
}

unsafe fn ensemble_step(name: &str, input: &[*const c_void]) -> Result<Option<Array>, String> {
    let mut place = ENSEMBLE.lock().unwrap_or_else(|e| e.into_inner());
    if let ("ensemble start", &[layout, u, v, options, n, use_gpu]) = (name, input) {
        *place = None;
        let layout = numbers(layout)?;
        if layout.len() != 7 || layout.iter().any(|&v| v.fract() != 0.0 || !(0.0..=1e6).contains(&v)) || layout[..6].iter().any(|&v| v < 1.0) || layout[0] % 2.0 != 0.0 || layout[0] < 4.0 {
            return Err("Wrong position of the windows.".into());
        }
        let l: Vec<usize> = layout.iter().map(|&v| v as usize).collect();
        let &[spline, linear, repeat] = numbers(options)? else { return Err("Wrong number of options.".into()) };
        if repeat != 0.0 && linear == 0.0 {
            return Err("The repeated correlation is only possible together with the linear correlation.".into());
        }
        let (u, v) = (numbers(u)?, numbers(v)?);
        let field = |d: &[f64]| Grid { h: l[2], w: l[3], d: d.iter().map(|&v| v as f32).collect() };
        let field = match u.len() {
            0 => None,
            n if n == l[2] * l[3] && v.len() == n && l[0] == 2 * l[1] => Some((field(u), field(v))),
            _ => return Err("Wrong size of the displacement.".into()),
        };
        let set = ensemble::Settings {
            layout: piv::Layout { ia: l[0], step: l[1], ny: l[2], nx: l[3], y0: l[4] - 1, x0: l[5] - 1 },
            pad: l[6], field, spline: spline != 0.0, linear_correlation: linear != 0.0, repeat: repeat != 0.0,
        };
        let pool = threads(n)?;
        let new = if number(use_gpu)? != 0.0 { with_card(|card| Ensemble::new(set, Some(card)))? } else { Ensemble::new(set, None)? };
        *place = Some((new, pool));
        return Ok(None);
    }
    let (ensemble, pool) = place.as_mut().ok_or("No ensemble correlation was started.")?;
    let (ny, nx) = ensemble.windows();
    match (name, input) {
        ("ensemble add", &[a, b, valid]) => {
            if size(a) != size(b) || mxGetClassID(valid) != LOGICAL || mxGetNumberOfElements(valid) != ny * nx {
                return Err("Image 1 and image 2 must have the same size, and one logical value per window is needed.".into());
            }
            let valid: Vec<bool> = values::<u8>(valid).iter().map(|&v| v != 0).collect();
            let (a, b) = (picture(a)?, picture(b)?);
            if ensemble.on_card {
                with_card(|card| pool.install(|| ensemble.add(&a, &b, &valid, Some(card))))?;
            } else {
                pool.install(|| ensemble.add(&a, &b, &valid, None))?;
            }
            Ok(None)
        }
        ("ensemble result", &[weight, gauss_2d]) => {
            let ia = ensemble.window_size();
            let weight = match mxGetNumberOfElements(weight) {
                0 => None,
                n if n == ia * ia && mxGetClassID(weight) == SINGLE => Some(values::<f32>(weight)),
                _ => return Err("Wrong size of the weights.".into()),
            };
            let gauss_2d = number(gauss_2d)? != 0.0;
            let r = if ensemble.on_card {
                with_card(|card| pool.install(|| ensemble.result(weight, gauss_2d, Some(card))))?
            } else {
                pool.install(|| ensemble.result(weight, gauss_2d, None))?
            };
            let layers: Vec<Grid> = (0..3).map(|k| Grid { h: ny, w: nx, d: r.iter().map(|r| r[k]).collect() }).collect();
            Ok(Some(all_layers(&layers)))
        }
        _ => Err("Unknown command, or wrong number of inputs.".into()),
    }
}

#[inline(never)]
unsafe fn ensemble(output: *mut Array, n_in: c_int, input: *const *const c_void) {
    let input = std::slice::from_raw_parts(input, n_in as usize);
    match guarded(|| unsafe { ensemble_step(&text(input[0]), &input[1..]) }) {
        Ok(Some(a)) => *output = a,
        Ok(None) => (),
        Err(text) => {
            let id = if text.contains(CARD_ERROR) { c"PIVlab:graphicsCard" } else { c"PIVlab:rust_mex" };
            stop(text, id)
        }
    }
}

unsafe fn optical_flow_run(input: &[*const c_void]) -> Result<Array, String> {
    if text(input[0]) != "optical flow" {
        return Err("Unknown command, or wrong number of inputs.".into());
    }
    let (h, w) = size(input[1]);
    if input[1..4].iter().any(|&a| mxGetClassID(a) != SINGLE || mxIsComplex(a) || mxIsSparse(a) || size(a) != (h, w)) {
        return Err("The images and the mask must be single, with the same size.".into());
    }
    let image = |k: usize| Grid { h, w, d: values::<f32>(input[k]).to_vec() };
    let &[n, eta, levels, median] = numbers(input[5])? else { return Err("Wrong number of options.".into()) };
    let whole = |v: f64, from: f64, to: f64| v.fract() == 0.0 && (from..=to).contains(&v);
    if !whole(n, 64.0, 8192.0) || !(n as usize).is_power_of_two() || !(eta > 0.0) || !whole(levels, 1.0, n.log2() - 3.0) || !whole(median, 0.0, 99.0) || median != 0.0 && median % 2.0 == 0.0 {
        return Err("Wrong settings.".into());
    }
    let n = n as usize;
    let patches = numbers(input[4])?;
    if patches.is_empty() || patches.len() % 2 != 0 || n > h.min(w)
        || patches.chunks_exact(2).any(|p| !whole(p[0], 1.0, (h - n + 1) as f64) || !whole(p[1], 1.0, (w - n + 1) as f64)) {
        return Err("Wrong position of the patches.".into());
    }
    let patches: Vec<(usize, usize)> = patches.chunks_exact(2).map(|p| (p[0] as usize - 1, p[1] as usize - 1)).collect();
    let set = wofv::Settings { eta: eta as f32, levels: levels as usize, median: median as usize };
    let pool = threads(input[6])?;
    let (a, b, valid) = (image(1), image(2), image(3));
    let calculate = |card: Option<&mut Card>| pool.install(|| wofv::analyse(&a, &b, &valid, &patches, n, &set, card));
    let result = if number(input[7])? != 0.0 { with_card(|card| calculate(Some(card)))? } else { calculate(None)? };
    Ok(all_layers(&result))
}

#[inline(never)]
unsafe fn optical_flow(output: *mut Array, input: *const *const c_void) {
    match guarded(|| unsafe { optical_flow_run(std::slice::from_raw_parts(input, 8)) }) {
        Ok(a) => *output = a,
        Err(text) => {
            let id = if text.contains(CARD_ERROR) { c"PIVlab:graphicsCard" } else { c"PIVlab:rust_mex" };
            stop(text, id)
        }
    }
}

fn ensemble_stop() {
    let old = ENSEMBLE.lock().unwrap_or_else(|e| e.into_inner()).take();
    if let Some(card) = CARD.lock().unwrap_or_else(|e| e.into_inner()).as_mut() {
        card.ensemble_stop();
    }
    drop(old);
}

/// Does the name of the command start with "ensemble"?
unsafe fn is_ensemble(a: *const c_void) -> bool {
    mxGetClassID(a) == CHAR && text(a).starts_with("ensemble")
}

#[inline(never)]
unsafe fn live(n_in: c_int, input: *const *const c_void) {
    if let Err(text) = guarded(|| unsafe { live_start(std::slice::from_raw_parts(input, n_in as usize)) }) {
        stop(text, c"PIVlab:rust_mex");
    }
}

unsafe fn live_result(n_out: c_int, output: *mut Array) -> Result<(), String> {
    let mut place = LIVE.lock().unwrap_or_else(|e| e.into_inner());
    let answer = place.as_ref().ok_or("No calculation was started.")?.try_recv();
    if let Err(TryRecvError::Empty) = answer {
        for k in 0..n_out.max(1) as usize {
            *output.add(k) = mxCreateNumericArray_730(2, [0usize, 0].as_ptr(), DOUBLE, 0);
        }
        return Ok(());
    }
    *place = None;
    let (layers, on_card, time) = answer.map_err(|e| e.to_string())??;
    *output = all_layers(&layers);
    for (k, value) in [on_card as u8 as f64, time].into_iter().enumerate().take((n_out - 1).max(0) as usize) {
        let a = mxCreateNumericArray_730(2, [1usize, 1].as_ptr(), DOUBLE, 0);
        *(mxGetData(a) as *mut f64) = value;
        *output.add(k + 1) = a;
    }
    Ok(())
}

unsafe fn scalar(value: f32, class: c_int) -> Array {
    let a = mxCreateNumericArray_730(2, [1usize, 1].as_ptr(), class, 0);
    *(mxGetData(a) as *mut f32) = value;
    a
}

#[inline(never)]
unsafe fn calculate(n_out: c_int, output: *mut Array, n_in: c_int, input: *const *const c_void) {
    match guarded(|| unsafe { run(n_in, input) }) {
        Ok((a, discarded)) => {
            *output = a;
            if n_out > 1 {
                *output.add(1) = scalar(discarded, SINGLE);
            }
        }
        Err(text) => {
            let id = if text.contains(CARD_ERROR) { c"PIVlab:graphicsCard" } else { c"PIVlab:rust_mex" };
            stop(text, id)
        }
    }
}

#[inline(never)]
unsafe fn prepare_image(output: *mut Array, n_in: c_int, input: *const *const c_void) {
    let input = std::slice::from_raw_parts(input, n_in as usize);
    match guarded(|| unsafe { images(&text(input[0]), &input[1..]) }) {
        Ok(Some(a)) => *output = a,
        Ok(None) => *output = mxCreateNumericArray_730(2, [0usize, 0].as_ptr(), DOUBLE, 0),
        Err(text) => stop(text, c"PIVlab:rust_mex"),
    }
}

/// Called by MATLAB. Nothing here may need a new processor before the check
#[no_mangle]
pub unsafe extern "C-unwind" fn mexFunction(n_out: c_int, output: *mut Array, n_in: c_int, input: *const *const c_void) {
    let ok = processor_ok();
    if n_in == 0 {
        *output = answer(ok as u8);
        if n_out > 1 {
            card(ok, n_out, output);
        }
    } else if ok && n_in == 1 && mxGetClassID(*input) == CHAR {
        command(*input, n_out, output);
    } else if ok && is_ensemble(*input) {
        ensemble(output, n_in, input);
    } else if ok && n_in == 7 {
        live(n_in, input);
    } else if ok && n_in == 8 {
        optical_flow(output, input);
    } else if ok && (3..=5).contains(&n_in) {
        prepare_image(output, n_in, input);
    } else if ok {
        calculate(n_out, output, n_in, input);
    } else {
        mexErrMsgIdAndTxt(c"PIVlab:rust_mex".as_ptr(), c"This processor is too old (AVX2 is needed).".as_ptr());
    }
}

#[inline(never)]
unsafe fn command(name: *const c_void, n_out: c_int, output: *mut Array) {
    match text(name).as_str() {
        "release" => release(),
        "ensemble stop" => ensemble_stop(),
        "free memory" => {
            let free = guarded(|| Ok(Card::find())).unwrap_or(None).map_or(0, |i| i.free);
            *output = mxCreateNumericArray_730(2, [1usize, 1].as_ptr(), DOUBLE, 0);
            *(mxGetData(*output) as *mut f64) = free as f64;
        }
        "live result" => match live_result(n_out, output) {
            Ok(()) => (),
            Err(text) => stop(text, c"PIVlab:rust_mex"),
        },
        _ => stop("Unknown command.".into(), c"PIVlab:rust_mex"),
    }
}

fn release() {
    let card = CARD.lock().unwrap_or_else(|e| e.into_inner()).take();
    let _ = guarded(|| {
        drop(card);
        Ok(())
    });
}

/// Outputs 2 to 4 of rust_mex()
#[inline(never)]
unsafe fn card(ok: bool, n_out: c_int, output: *mut Array) {
    let info = if ok { guarded(|| Ok(Card::find())).unwrap_or(None) } else { None };
    *output.add(1) = answer(info.as_ref().map_or(0, |i| 1 + i.integrated as u8));
    if n_out > 2 {
        let name = info.as_ref().map_or(String::new(), |i| i.name.replace('\0', ""));
        *output.add(2) = mxCreateString(std::ffi::CString::new(name).unwrap().as_ptr());
    }
    if n_out > 3 {
        *output.add(3) = mxCreateNumericArray_730(2, [1usize, 1].as_ptr(), DOUBLE, 0);
        *(mxGetData(*output.add(3)) as *mut f64) = info.map_or(0.0, |i| i.memory as f64);
    }
}

#[inline(never)]
unsafe fn answer(value: u8) -> Array {
    let a = mxCreateNumericArray_730(2, [1usize, 1].as_ptr(), UINT8, 0);
    *(mxGetData(a) as *mut u8) = value;
    a
}
