# Rust versions of PIVlab algorithms

## Least squares matching, used by PIVlab
`src/lsm.rs` = `+piv/piv_FFTlsm.m` on the processor, `src/gpu_lsm.rs` on the graphics card. PIVlab calls it with `piv.piv_FFTlsm_rust` (entry "Least squares matching (fast, Rust)", command line `Algorithm="lsm_rust"`).
All options of `piv_FFTlsm` work: 1 to 4 passes, any even window size, mask, ROI, auto-correlation. Odd window sizes: `piv_FFTlsm` is used.

- `build_lsm_mex` builds `+piv/lsm_mex.mexw64` for processors with AVX2 (x86-64-v3). Close MATLAB first if the MEX file was used. Build files are in the temp folder.
- `[ok, card, name, memory] = piv.lsm_mex()` checks the processor and looks for a graphics card (`piv.rust_available`, `piv.rust_gpu_available`).
- Licence texts of the packages inside: `+piv/lsm_mex_licenses.txt` (`make_licenses.py`), must be published together with the MEX file.
- `matlab_lsm_test` compares with `piv_FFTlsm` (56 cases), `matlab_lsm_dark` shows where they differ, `matlab_lsm_speed` measures the time. Unit test: `unittests/test_core_piv_fftlsm_rust.m`.

Time per pair in ms, without reading and pre-processing (`matlab_lsm_speed`, `matlab_lsm_25mp`; i9-14900K, all cores, RTX 5060 Ti, 2026-12-30):

| Image, passes | MATLAB | MATLAB graphics card | Rust | Rust graphics card |
|---|---|---|---|---|
| 1392 x 1040, 64/32 | 565 | 58 | 46 | 17 |
| 1392 x 1040, 64/32/16 | 743 | 90 | 59 | 24 |
| 2560 x 2080, 64/32 | 2018 | 203 | 118 | 49 |
| 2560 x 2080, 64/32/16 | 2456 | 315 | 159 | 73 |
| 5120 x 5120, 64/32 | 9590 | 1030 | 560 | 220 |
| 5120 x 5120, 64/32/16 | 11300 | 1410 | 710 | 310 |

Series in PIVlab with reading and pre-processing, 64/32/16, 24 workers (`matlab_lsm_series`, image pairs per second):

| | 1392 x 1040 | 5120 x 5120 |
|---|---|---|
| MATLAB, processor | 4.5 | 0.18 |
| MATLAB, graphics card | 9.7 | 0.66 |
| Rust, processor | 32 | 1.6 |
| Rust, graphics card, read-ahead (one MATLAB calculates, the workers prepare the images) | 29 | 2.3 |
| Rust, graphics card used by several workers (own loop) | 41 / 62 / 89 / 57 (4 / 8 / 16 / 24 workers) | 1.6 / 2.2 (2 / 3 workers) |

PIVlab picks the way itself (`piv.gpu_workers`): as many workers as fit into 80 % of the memory of the card, at most 16; read-ahead if fewer than 4 fit.
Afterwards the workers give the memory back (`piv.release_gpu`), otherwise MATLAB's graphics card algorithms get too little. Measured through `pivlab.analyze`, 24 workers in the pool, 8 GB, pairs/s:

| Image (pairs) | workers on the card | several workers | read-ahead | processor |
|---|---|---|---|---|
| 1392 x 1040 (200) | 16 | 58.5 | 29.5 | 32.6 |
| 2560 x 2080 (80) | 9 | 17.1 | 10.8 | 8.3 |
| 3400 x 3000 (48) | 6 | 7.5 | 5.7 | 4.4 |
| 4000 x 4000 (32) | 4 | 3.8 | 3.7 | 2.4 |

To go back to read-ahead only: delete the first `if` block and `all_on_the_workers` in `+piv/analyze_pairs_gpu.m`, and `+piv/gpu_workers.m`.

25 megapixels: 4 workers at the same time are too much for 8 GB, the graphics card is lost (error `PIVlab:graphicsCard`).

Difference to MATLAB: median about 1e-6 px. Simulated images: at most 0.00003 px. Jet images, 64/32/16: 0.2 to 0.3 % of the vectors differ by > 0.1 px,
almost all in the dark strip at the right edge without particles; MATLAB on the processor and on the graphics card differ there by 0.2 to 0.4 %.
Compared with a version in double precision, Rust was closer than MATLAB for Jet pairs 1 and 3. Pair 2: one vector is exactly at the limit of the median test (5.0005, limit 5).

Graphics card:
- Vulkan (package `wgpu`). Window sizes that are not 8, 16, 32 or 64 px: the FFT pass runs on the processor.
- With several cards: the one with the largest own memory. Chips without own memory are not used: Intel UHD 770 was 2 to 3.5x slower than the processor.
- Needs 76 bytes per pixel + 0.27 GB, at most 80 % of the memory of the card. After an error of the card, PIVlab calculates the pair on the processor.
- `examples/lsm_card.rs` compares processor and graphics card (argument: number of the card).
- MATLAB does not give back the memory of the graphics card. Measure the Rust version first.

Learned:
- Windows whose grey values change only in x or only in y have no peak, only a ridge. MATLAB gives NaN there because of exact zeros. In Rust this must be tested (`is_stripe`), rounding errors looked like a peak.
- Two windows share one FFT: all windows are scaled first, otherwise a bright one disturbs a dark one.

# piv_FFTmulti in Rust

Rust version of the main cross-correlation of PIVlab (`+piv/piv_FFTmulti.m`), for the processor and for the graphics card. Made for a speed comparison, 2026-12-29.

## Included
- Multipass FFT with window deformation, validation and smoothing between the passes, 2x3-point Gauss fit
- Correlation coefficient and second peak
- Last pass linear or spline (PIVlab default)
- Pre-processing with the PIVlab defaults: auto contrast and CLAHE (own implementation, at most 1 grey level different)

Not included: masks, ROI, linear correlation, repeated correlation, repeated last pass, 2D Gauss fit, uncertainty.

## Start
Rust is in `%USERPROFILE%\.cargo\bin`. In the folder `rust_piv`:

    matlab -batch "matlab_reference"      reference results and MATLAB times of one image pair
    matlab -batch "matlab_series"         PIVlab on a series of 400 pairs (6 minutes)
    cargo run --release                   difference to MATLAB, time of one image pair
    cargo run --release series            difference and time for the series (3 minutes)

The MATLAB scripts have to run first: they write the images and the reference results to `data`.

## Results
Core i9-14900K, GeForce RTX 5060 Ti, MATLAB R2026b, Jet images 1392 x 1040, windows 64/32/16, 50 % overlap, spline in the last pass.

One image pair, without pre-processing (median):

| | MATLAB | Rust |
|---|---|---|
| 1 core | 719 ms | 116 ms |
| all cores | 322 ms | 19 ms |
| graphics card | 61 ms | 16 ms |

Series, with reading and pre-processing (image pairs per second):

| | PIVlab | Rust |
|---|---|---|
| 1 core | 1.3 | 7.9 |
| processor, 8 workers | 7.3 | 53 |
| processor, 24 workers | 8.0 | 86 |
| processor, 32 workers | 7.6 | 103 |
| graphics card + processor | 16.6 (24 workers) | 152 (8 workers) |

Difference of u and v to MATLAB, all 5 pairs, same input images: median 0.000003 px, 99 % below 0.0002 px (graphics card: 0.00001 and 0.004 px).
0.01 % of the vectors differ by more than 0.1 px (graphics card 0.03 %). The ones that were looked at are mostly in dark areas without particles.

## Inside MATLAB (MEX file)
`build_mex` (build files in the temp folder) builds `piv_rust_mex.mexw64`; `piv_rust.m` calls it (`help piv_rust`). `matlab_mex_test` checks it against `piv_FFTmulti`, `matlab_mex_series` measures a series of 400 pairs.
PIVlab itself does not use it. The MEX file stays loaded until MATLAB is closed: close MATLAB before building it again.

One image pair, without pre-processing: 117 ms (1 core), 24 ms (all cores), 16 ms (graphics card).

Series of 400 pairs, with reading and pre-processing (image pairs per second):

| | processor | with graphics card |
|---|---|---|
| PIVlab, 24 workers | 8.0 | 16.6 |
| MEX instead of piv_FFTmulti, 8 workers | 40 | 77 |
| MEX instead of piv_FFTmulti, 24 workers | 63 | 105 |
| MEX without parallel pool, pre-processing in Rust | 54 | 78 |
| only Rust | 103 | 152 |

- Best with the graphics card: every worker uses the card itself. The way of `piv.analyze_pairs_gpu` (only one MATLAB uses the card) gives 47 pairs/s.
- Reading and pre-processing in MATLAB take 50 ms per pair on one core, the MEX file 116 ms.
- The measuring loop does a little less than `pivlab.analyze` (no masks, results are not put together).

## Notes
- Two windows share one FFT (real and imaginary part). A window with only one grey value must be left out completely, otherwise it gets rounding errors of the other window.
- `smoothn` continues with the last smoothing parameter that `fminbnd` tested, not with the best one. The Rust version does the same.
- `pivlab.analyze` returns v with the opposite sign of `piv_FFTmulti`.
- The graphics card version uses Vulkan (package `wgpu`), window sizes up to 64 px. Between the passes the vectors go back to the processor.
