# Rust version of the PIV algorithms

Everything that PIVlab needs to calculate with the Rust version (Windows, processors with AVX2):

- `rust_mex.mexw64`: the calculation. Built with `rust_piv/build_rust_mex.m` from the source code in `rust_piv`
- `rust_mex_licenses.txt`: licence texts of the packages inside of it
- `piv_FFTmulti.m`, `piv_FFTlsm.m`: same inputs and outputs as in `+piv`
- `optical_flow.m`: optical flow, called by `wOFV.analyze`
- `possible.m`: which analyses the Rust version can do. `piv.uses_rust` picks the version, `piv.analyze_prepared_pair` starts it
- `image_step.m`: fast reading and pre-processing of images, or `[]` if MATLAB must do it
- `live_start.m`, `live_result.m`: displacement in the PIV preview, calculated in the background
- `available.m`, `gpu_available.m`, `gpu_memory.m`, `gpu_workers.m`, `release_gpu.m`: processor and graphics card of this computer

Without the MEX file, or if it does not run on this computer, PIVlab calculates everything in MATLAB.
