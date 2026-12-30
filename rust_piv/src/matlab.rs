//! MATLAB functions, and what the MEX file (mex.rs) needs
use std::ffi::{c_char, c_int, c_void, CStr, CString};

pub type Array = *mut c_void;

#[link(name = "libmx")]
extern "C-unwind" {
    pub fn mxGetData(a: *const c_void) -> *mut c_void;
    pub fn mxGetScalar(a: *const c_void) -> f64;
    pub fn mxGetClassID(a: *const c_void) -> c_int;
    pub fn mxIsComplex(a: *const c_void) -> bool;
    pub fn mxIsSparse(a: *const c_void) -> bool;
    pub fn mxGetNumberOfElements(a: *const c_void) -> usize;
    pub fn mxGetNumberOfDimensions_730(a: *const c_void) -> usize;
    pub fn mxGetDimensions_730(a: *const c_void) -> *const usize;
    pub fn mxCreateString(text: *const c_char) -> Array;
    pub fn mxCreateUninitNumericArray(n: usize, dims: *const usize, class: c_int, complex: c_int) -> Array;
    pub fn mxCreateNumericArray_730(n: usize, dims: *const usize, class: c_int, complex: c_int) -> Array;
}
#[link(name = "libmex")]
extern "C-unwind" {
    pub fn mexErrMsgIdAndTxt(id: *const c_char, text: *const c_char, ...);
    pub fn mexLock();
}
pub const DOUBLE: c_int = 6;
pub const SINGLE: c_int = 7;
pub const UINT8: c_int = 9;
pub const UINT16: c_int = 11;

pub unsafe fn number(a: *const c_void) -> Result<f64, String> {
    let class = mxGetClassID(a);
    if mxGetNumberOfElements(a) != 1 || !(class == 3 || (DOUBLE..=15).contains(&class)) || mxIsSparse(a) {
        return Err("The settings must be single numbers.".into());
    }
    Ok(mxGetScalar(a))
}

/// Run a calculation. An error in Rust must not end MATLAB
pub fn guarded<T>(f: impl FnOnce() -> Result<T, String>) -> Result<T, String> {
    static LOCK: std::sync::Once = std::sync::Once::new();
    LOCK.call_once(|| unsafe { mexLock() }); // the threads must not lose their code with "clear mex"
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)).unwrap_or_else(|e| {
        Err(format!("Internal error: {}", e.downcast_ref::<String>().cloned()
            .or(e.downcast_ref::<&str>().map(|s| s.to_string())).unwrap_or_default()))
    })
}

/// MATLAB error. MATLAB leaves this function without cleaning up: copy the text to a fixed place first
pub unsafe fn stop(message: String, id: &CStr) {
    static mut TEXT: [u8; 512] = [0; 512];
    let c = CString::new(message.replace('\0', "")).unwrap_or_default();
    let bytes = c.as_bytes();
    let n = bytes.len().min(511);
    let to = &raw mut TEXT as *mut u8;
    std::ptr::copy_nonoverlapping(bytes.as_ptr(), to, n);
    *to.add(n) = 0;
    drop(c);
    drop(message);
    mexErrMsgIdAndTxt(id.as_ptr(), c"%s".as_ptr(), to);
}
