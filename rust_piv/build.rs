// MEX file: where the MATLAB libraries are (set by build_rust_mex.m)
fn main() {
    println!("cargo:rerun-if-env-changed=MATLAB_LIB");
    if let Ok(folder) = std::env::var("MATLAB_LIB") {
        println!("cargo:rustc-link-search=native={folder}");
    }
}
