//! MATLAB interface of the least squares matching, called by piv.piv_FFTlsm_rust
//! [ok, card, name, memory] = lsm_mex()
//!   ok               1: this processor can run the calculation
//!   card             0: no graphics card, 1: graphics card, 2: only a graphics chip without own memory (slower than the processor)
//!   name, memory     of the graphics card that is used [bytes]
//! lsm_mex('release')
//!   gives the memory of the graphics card back. The next calculation takes it again
//! [result, discarded] = lsm_mex(image1, image2, masked, windows, step, mask_auto, matching_passes, threads, use_gpu)
//!   image1, image2   h x w, uint8, uint16, single or double
//!   masked           h x w logical, or []
//!   use_gpu          1: graphics card. If it fails, the error has the identifier PIVlab:graphicsCard
//!   result           single, ny x nx x 10, see lsm::Output
//!   discarded        vectors that were discarded after the first pass [%]
use crate::gpu_lsm::Card;
use crate::grid::Grid;
use crate::lsm;
use crate::matlab::*;
use rayon::prelude::*;
use std::collections::HashMap;
use std::ffi::{c_int, c_void};
use std::sync::{Arc, Mutex};

const LOGICAL: c_int = 3;
const CHAR: c_int = 4;

// kept between the calls: starting threads takes time
// the graphics card, with its memory
static CARD: Mutex<Option<Card>> = Mutex::new(None);
// start of the error messages of the graphics card
const CARD_ERROR: &str = "Graphics card: ";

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

unsafe fn image(a: *const c_void) -> Result<Grid, String> {
    if mxIsComplex(a) || mxIsSparse(a) {
        return Err("The images must be normal, real arrays.".into());
    }
    let (h, w) = size(a);
    let n = h * w;
    if n == 0 {
        return Err("The images are empty.".into());
    }
    let p = mxGetData(a);
    let d = match mxGetClassID(a) {
        UINT8 => std::slice::from_raw_parts(p as *const u8, n).par_iter().with_min_len(65536).map(|&v| v as f32 / 255.0).collect(),
        UINT16 => std::slice::from_raw_parts(p as *const u16, n).par_iter().with_min_len(65536).map(|&v| v as f32 / 65535.0).collect(),
        SINGLE => std::slice::from_raw_parts(p as *const f32, n).to_vec(),
        DOUBLE => std::slice::from_raw_parts(p as *const f64, n).par_iter().with_min_len(65536).map(|&v| v as f32).collect(),
        _ => return Err("The images must be uint8, uint16, single or double.".into()),
    };
    Ok(Grid { h, w, d })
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

unsafe fn run(n_in: c_int, input: *const *const c_void) -> Result<(Array, f32), String> {
    if n_in != 9 {
        return Err("9 inputs are needed, see piv.piv_FFTlsm_rust".into());
    }
    let input = std::slice::from_raw_parts(input, 9);
    let threads = number(input[7])?;
    if !(1.0..=256.0).contains(&threads) {
        return Err("The number of threads must be between 1 and 256.".into());
    }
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
    if mxGetClassID(input[3]) != DOUBLE || mxIsSparse(input[3]) || mxIsComplex(input[3]) {
        return Err("The window sizes must be double.".into());
    }
    let count = mxGetNumberOfElements(input[3]);
    if !(1..=4).contains(&count) {
        return Err("1 to 4 window sizes are needed.".into());
    }
    let sizes = std::slice::from_raw_parts(mxGetData(input[3]) as *const f64, count);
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
    if h.min(w) < largest + if count > 1 { step.max(largest / 2) } else { 0 } || h.min(w) < 16 || h.min(w) / step * step < largest + 1 {
        return Err("The images are too small for this window size.".into());
    }
    let mask_auto = number(input[5])? != 0.0;
    let matching_passes = number(input[6])?;
    if !(1.0..=20.0).contains(&matching_passes) {
        return Err("The number of matching passes must be between 1 and 20.".into());
    }
    let use_gpu = number(input[8])? != 0.0;
    let set = lsm::Settings { windows, step, mask_auto, matching_passes: matching_passes as usize };
    let pool = {
        let mut pools = POOLS.lock().unwrap_or_else(|e| e.into_inner());
        let pools = pools.get_or_insert_with(HashMap::new);
        let threads = threads as usize;
        if !pools.contains_key(&threads) {
            pools.insert(threads, Arc::new(rayon::ThreadPoolBuilder::new().num_threads(threads).build().map_err(|e| e.to_string())?));
        }
        pools[&threads].clone()
    };
    let (a, b) = (image(input[0])?, image(input[1])?);
    let r = if use_gpu {
        with_card(|card| pool.install(|| lsm::analyse(&a, &b, masked.as_deref(), &set, Some(card))))?
    } else {
        pool.install(|| lsm::analyse(&a, &b, masked.as_deref(), &set, None))?
    };
    let (ny, nx) = (r.layers[0].h, r.layers[0].w);
    let dims = [ny, nx, lsm::LAYERS];
    let result = mxCreateNumericArray_730(3, dims.as_ptr(), SINGLE, 0);
    let all = std::slice::from_raw_parts_mut(mxGetData(result) as *mut f32, ny * nx * lsm::LAYERS);
    for (o, g) in all.chunks_exact_mut(ny * nx).zip(&r.layers) {
        o.copy_from_slice(&g.d);
    }
    Ok((result, r.discarded))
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
            let id = if text.contains(CARD_ERROR) { c"PIVlab:graphicsCard" } else { c"PIVlab:lsm_mex" };
            stop(text, id)
        }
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
        release();
    } else if ok {
        calculate(n_out, output, n_in, input);
    } else {
        mexErrMsgIdAndTxt(c"PIVlab:lsm_mex".as_ptr(), c"This processor is too old (AVX2 is needed).".as_ptr());
    }
}

/// lsm_mex('release')
#[inline(never)]
fn release() {
    let card = CARD.lock().unwrap_or_else(|e| e.into_inner()).take();
    let _ = guarded(|| {
        drop(card);
        Ok(())
    });
}

/// Outputs 2 to 4 of lsm_mex()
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
