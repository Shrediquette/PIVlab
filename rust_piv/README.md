# Rust versions of PIVlab algorithms

This folder: source code, build script, comparisons with MATLAB. What PIVlab needs to run is in `+piv_rust` (one MEX file, Windows, processors with AVX2).
`src/piv.rs` = `piv_rust.piv_FFTmulti`, `src/lsm.rs` = `piv_rust.piv_FFTlsm`, `src/ensemble.rs` = correlation in `piv.piv_FFTensemble`,
`src/wofv.rs` = `wOFV.analyze` (optical flow, see `dev_notes/optical_flow.md`).

PIVlab picks the version itself (`piv.uses_rust`): Rust if it runs on this computer and has all the options (`piv_rust.possible`), otherwise MATLAB.
Command line: `Rust=false` forces the MATLAB version. The stereo-PIV disparity analysis does the same.
The graphics card calculates all window sizes.
Always MATLAB: `piv.SuggestPIVsettings` (needs correlation matrices or repeated correlation).

- `build_rust_mex` builds `+piv_rust/rust_mex.mexw64` (x86-64-v3). Close MATLAB first if the MEX file was used. Build files are in the temp folder.
- `[ok, card, name, memory] = piv_rust.rust_mex()` checks the processor and looks for a graphics card (`piv_rust.available`, `piv_rust.gpu_available`).
- Licence texts of the packages inside: `+piv_rust/rust_mex_licenses.txt` (`make_licenses.py`), must be published together with the MEX file.
- `src/gpu.rs`: graphics card, both algorithms (Vulkan, package `wgpu`). Rust is in `%USERPROFILE%\.cargo\bin`.

## Multipass FFT
`src/piv.rs` = `+piv/piv_FFTmulti.m`. All options work, except: uncertainty, correlation matrices, odd window sizes, windows that become larger in a
later pass. There, PIVlab uses `piv.piv_FFTmulti`.

- `matlab_fft_test` compares with `piv_FFTmulti` (23 settings x 6 images), `matlab_fft_speed` measures time and difference. Unit test: `unittests/test_core_piv_fftmulti_rust.m`.
- Without MATLAB: `matlab -batch "matlab_reference"`, then `cargo run --release` (or `cargo run --release series`, needs `matlab_series`).

Time per pair in ms, without reading and pre-processing (`matlab_fft_speed`; i9-14900K, all cores, RTX 5060 Ti, 2026-12-30; last column 2026-12-31 with the new FFT, before in brackets):

| Image, passes | MATLAB | MATLAB graphics card | Rust | Rust graphics card |
|---|---|---|---|---|
| 1392 x 1040, 64/32 | 214 | 39 | 20 | 12 (15) |
| 1392 x 1040, 64/32/16 | 312 | 57 | 23 | 14 (18) |
| 2560 x 2160, 64/32 | 584 | 122 | 59 | 33 (42) |
| 2560 x 2160, 64/32/16 | 1013 | 208 | 74 | 41 (54) |
| 5120 x 5120, 64/32 | 2642 | 569 | 256 | 140 (181) |
| 5120 x 5120, 64/32/16 | 4716 | 767 | 338 | 190 (252) |

Other tables: measured before the new FFT. `pivlab.analyze`, 200 pairs, 8 workers, 3 passes, median of 3 runs: 2.3 instead of 2.5 s.

PIVlab window, demo images (200 pairs, 2.4 MP), everything included, in s:

| | 8 workers | 20 workers |
|---|---|---|
| MATLAB, processor | 23.5 | 20.1 |
| MATLAB, graphics card | 14.3 | 14.8 |
| Rust, processor | 9.8 | 6.0 |
| Rust, graphics card | 5.7 to 6.0 (first run 7.8) | 5.0 to 5.1 (first run 7.1) |

8, 12, 16 or 20 workers on the card: 5.6 / 5.1 / 5.2 / 5.2 s, so the limit of 12 in `piv_rust.gpu_workers` fits here, too.
5120 x 5120, 24 pairs, 64/32/16, `pivlab.analyze` with 20 workers: Rust card 2.2, Rust processor 1.9, MATLAB card 1.05 pairs/s.

Stereo-PIV disparity (edge-stereo recording, 6174 x 4592 px, first window about 750 px, 5 pairs, 3 passes): 60 instead of 138 s. 3 of 7990 vectors differ by > 0.05 px or
are only valid in one version, disparity map: median 0.009, max 0.1 px (estimated accuracy of the map: 0.5 px rms).

Large windows on the graphics card (2026-12-30, before: only 8, 16, 32 and 64 px). 200 pairs of 2.4 MP, 3 passes, `pivlab.analyze`, everything included, in s (8 / 20 workers):

| First window, passes 2 and 3 | before | now | processor (8 workers) |
|---|---|---|---|
| FFT 64, 32/16 | 5.4 / 4.4 | 5.5 / 4.4 | 11.1 |
| FFT 128, 64/32 | 6.6 / 5.4 | 5.2 / 4.4 | 11.2 |
| FFT 256, 128/64 | 8.8 / 7.4 | 5.7 / 4.6 | 11.4 |
| Least squares matching 128, 64/32 | 6.6 / 5.9 | 5.6 / 5.0 | 16 |
| Least squares matching 256, 128/64 | 8.9 / 8.0 | 5.8 / 5.1 | 15 |

5120 x 5120, 24 pairs, 20 workers, first window 64, 128 or 256 px: FFT 9.5 to 9.9 s (processor 12.0 to 12.5), least squares matching 128 px 9.3 s (18.1).
Disparity (746/256 px), 8 pairs, one pass: serial 29.4 s (processor 33.0, MATLAB 60.6); with 8 or 20 workers no gain, because reading and pre-processing take most of the time.

Difference to MATLAB: simulated images median 0.000002 px, only single vectors in 25 megapixels differ by > 0.01 px. Jet images, 64/32/16: 0.01 to 0.03 % of the
vectors differ by > 0.1 px, as between processor and graphics card in MATLAB (0.01 %), and 0.3 % have no vector in Rust only: dark strip at the edge, grey values change only
in x or only in y (see "Learned"). Correlations without a clear peak depend on the last digit: no particles in one of the images, repeated last pass
in dark areas (2 % of the vectors > 0.1 px; MATLAB card 0.6 %), repeated correlation + 2D Gauss of pure noise.
The second peak can be another one if several have the same height.

## Least squares matching
`src/lsm.rs` = `+piv/piv_FFTlsm.m` on the processor, `src/gpu.rs` on the graphics card. All options of `piv_FFTlsm` work: 1 to 4 passes, any even window size, mask, ROI, auto-correlation. Odd window sizes: PIVlab uses `piv.piv_FFTlsm`.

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

PIVlab picks the way itself (`piv_rust.gpu_workers`): as many workers as fit into the free memory of the card (minus 10 % of its size), at most 12; read-ahead if fewer than 4 fit.
Afterwards the workers give the memory back (`piv_rust.release_gpu`), otherwise MATLAB's graphics card algorithms get too little. Measured through `pivlab.analyze`, 24 workers in the pool, 8 GB, pairs/s:

(Table measured before the free memory was used, with an empty card.)

| Image (pairs) | workers on the card | several workers | read-ahead | processor |
|---|---|---|---|---|
| 1392 x 1040 (200) | 16 | 58.5 | 29.5 | 32.6 |
| 2560 x 2080 (80) | 9 | 17.1 | 10.8 | 8.3 |
| 3400 x 3000 (48) | 6 | 7.5 | 5.7 | 4.4 |
| 4000 x 4000 (32) | 4 | 3.8 | 3.7 | 2.4 |

If the memory is full, Windows moves it to the normal memory: 200 pairs of 2.4 MP took 18 s with 14 workers after a run of piv_FFTmulti on the card (MATLAB keeps 1.6 GB), 6 s with the right number.
Vulkan does not know the memory of other programs, the performance counters of Windows do (`memory_in_use` in `gpu.rs`).

To go back to read-ahead only: delete the `if piv.uses_rust(s)` block in `+piv/analyze_pairs.m`, and `+piv_rust/gpu_workers.m`.

25 megapixels: 4 workers at the same time are too much for 8 GB, the graphics card is lost (error `PIVlab:graphicsCard`).

Difference to MATLAB: median about 1e-6 px. Simulated images: at most 0.00003 px. Jet images, 64/32/16: 0.2 to 0.3 % of the vectors differ by > 0.1 px,
almost all in the dark strip at the right edge without particles; MATLAB on the processor and on the graphics card differ there by 0.2 to 0.4 %.
Compared with a version in double precision, Rust was closer than MATLAB for Jet pairs 1 and 3. Pair 2: one vector is exactly at the limit of the median test (5.0005, limit 5).

Graphics card:
- Vulkan (package `wgpu`). One FFT for all algorithms and window sizes (2026-12-31): `fast_fft.rs` writes the shaders. Small windows: one workgroup calculates several windows in
  its fast memory (`fast_windows.wgsl`). Large windows stay in the graphics memory, FFT line by line (`fast_large.wgsl`).
  Image 1 is turned by 180 degrees and image 2 is the imaginary part: the correlation is the imaginary part of the inverse FFT of the squared FFT. No sorting and few steps through the memory.
- Sizes with prime factors up to 13 directly. The others (e.g. 34, 74, 746 px): zeros around the window, then the matrix is folded. These are 1.5 to 2x slower than their neighbours.
  `cargo run --release --example windows` compares all sizes with the processor.
- Before (small sizes such as 20 or 40 px on the processor, 100 px with the method of Bluestein) / now, 2560 x 2160, ms per pair (`piv_rust`): FFT 80/40/20 101 / 41, 200/100/50 114 / 52, 746/256 121 / 128,
  least squares matching 64/32/16 74 / 58, 128/64/32 63 / 50, 100/40/20 109 / 53. `pivlab.analyze`, 200 pairs, 8 workers: FFT 80/40/20 6.9 / 2.5 s, least squares matching 64/32/16 3.0 / 2.7 s.
- With several cards: the one with the largest own memory. Chips without own memory are not used: Intel UHD 770 was 2 to 3.5x slower than the processor.
- FFT and least squares matching: when several MATLAB workers use the card (`use_gpu` = 2, `run.m` sets it on a worker), images with more than 2.5 million pixels (`IMAGE_PART` in `gpu.rs`) are
  calculated in parts (pixel columns): every pass copies a part of both images to the card, deforms it and correlates or matches its windows. Validation and smoothing get the whole vector
  field, so the result is exactly the same as with the whole image (random combinations of images and settings: 194 FFT, 92 least squares matching).
  One MATLAB alone is slower with parts (25 MP: FFT 228 instead of 181 ms, least squares matching 302 instead of 179 ms), it uses the whole image, like the live preview. Only if that does not fit into the memory: parts.
- The card gives memory in blocks of 16 to 32 MB (`memory_hints` in `gpu.rs`). With the standard of wgpu (256 MB) every worker took up to 270 MB more.
- 8 and 16 bit images are copied as they are, the card adds the margin and converts them (`unpack.wgsl`).
- Least squares matching needs 76 bytes per pixel + 0.15 GB, FFT 36 (robustness Extreme: 52) + 0.15 GB, with several workers not more than 2.5 million pixels at the same time, at most 80 % of the memory of the card. After an error of the card, PIVlab calculates the pair on the processor.
- `examples/lsm_card.rs` compares processor and graphics card (argument: number of the card).
- MATLAB does not give back the memory of the graphics card. Measure the Rust version first.

Learned:
- Loops over blocks of 8 values forget the rest: until 2026-12-31, the correlation coefficient on the processor was up to 0.013 wrong for windows such as 34, 42 or 74 px (not a multiple of 4).
- Windows whose grey values change only in x or only in y have no peak, only a ridge. MATLAB gives NaN there because of exact zeros. In Rust this must be tested (`is_stripe`), rounding errors looked like a peak.
- Two windows share one FFT: all windows are scaled first, otherwise a bright one disturbs a dark one.
- `smoothn` continues with the last smoothing parameter that `fminbnd` tested, not with the best one. The Rust version does the same.

## Ensemble correlation
`piv.piv_FFTensemble(use_rust=1)`. MATLAB reads the images and calculates the vectors between the passes, Rust does the image deformation, the
correlation and the peaks: `ensemble start` (new pass), `ensemble add` (one pair), `ensemble result`, `ensemble stop` (gives the memory back).

- Same windows, FFT and shaders as the multipass FFT. The correlation matrix of every pair is added to the sum, on the graphics card too.
- Windows are scaled before the FFT. The matrix is multiplied with the contrast of both windows before it is added, so every pair counts as in MATLAB.
- Windows whose grey values change only in x or only in y are not added (see Learned).
- After an error of the graphics card: processor. After any other error: MATLAB version.
- Unit test: `unittests/test_core_piv_ensemble.m`

1936 x 1216, 64/32/16, 200 pairs, everything included, in s (i9-14900K, RTX 5060 Ti, 2026-12-30):

| | MATLAB, processor | MATLAB, graphics card | Rust, processor | Rust, graphics card |
|---|---|---|---|---|
| Standard | 68 | 7.4 | 6.1 | 4.0 |
| High | | 8.7 | 7.1 | 5.7 |
| Extreme | | 32 | 13.4 | 13.0 |

26 MP, s per pair (Standard / High / Extreme): MATLAB graphics card 0.75 / 1.0 / 2.2, Rust processor 0.33 / 0.40 / 0.77, Rust graphics card 0.23 / 0.32 / 0.73.

New FFT on the graphics card (2026-12-31, not in the tables above): 80 demo pairs, 64/32/16, Standard / High / Extreme 1.6 / 2.0 / 3.8 s before, 1.5 / 1.5 / 1.8 s now.

## Reading and pre-processing
`piv_rust.image_step` does single steps and gives `[]` if a step is not possible (no Rust on this computer, other image or file type). Then the calling
function uses MATLAB as before.

- `src/prepare.rs`: `stretchlim`, `imadjust` + `adapthisteq` for uint8 and uint16, same grey values as MATLAB. Called by `piv.prepare_image` and `preproc.PIVlab_preproc`.
  Always MATLAB: high-pass, Wiener filter, everything with intensity capping, images with decimal numbers
- `src/rectify.rs`: `stereo.rectify_map`, at most 1 of 65535 grey levels different
- `src/tiff.rs`: first image of uncompressed grey TIFF files with 8 or 16 bit. Called by `import.imread_wrapper`. All others: `imread`
- Unit test: `unittests/test_core_piv_rust_images.m`

`pivlab.analyze`, FFT 64/32/16, everything included, in s (before / now, 2026-12-30):

| | 8 workers | 20 workers |
|---|---|---|
| 200 pairs of 2.4 MP, graphics card | 5.4 / 3.4 | 4.4 / 3.2 |
| 200 pairs of 2.4 MP, processor | 11.2 / 8.9 | 6.6 / 5.5 |
| 40 pairs of 26 MP, graphics card | 23.4 / 10.3 | 23.5 / 10.4 |
| 40 pairs of 26 MP, processor | 28.8 / 20.5 | 19.2 / 15.1 |

Disparity, 8 pairs of 28 MP, one pass, graphics card: 30.7 / 9.5 s without parallel processing, 18.1 / 10.4 s with 8 workers.

## Displacement in the PIV preview
`src/live.rs`: binning, contrast and multipass FFT of one pair, as `acquisition.realtime_calculate`. MATLAB does not allow MEX files on its background
workers, so the MEX file has its own background thread: `piv_rust.live_start` copies the images and returns, `piv_rust.live_result` gives the result when
it is ready. If the graphics card fails, the same pair is calculated on the processor. After any other error, `acquisition.realtime_piv` continues with MATLAB.

One pair of 8 bit images, in ms (i9-14900K, RTX 5060 Ti, 2026-12-30). The capture loop only waits for start and result, about 5 ms together at 1936 x 1216:

| Image, binning | MATLAB processor | MATLAB graphics card | Rust processor | Rust graphics card |
|---|---|---|---|---|
| 1936 x 1216, 1 | 324 | 63 | 38 | 34 |
| 1936 x 1216, 2 | 62 | 14 | 10 | 10 |
| 2448 x 2048, 1 | 660 | 91 | 75 | 62 |
| 5120 x 4096, 1 | 2823 | 406 | 306 | 252 |
| 5120 x 4096, 2 | 539 | 63 | 59 | 56 |
