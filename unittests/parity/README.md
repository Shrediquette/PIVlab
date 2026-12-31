# GUI parity check

Checks that a code change does not alter what the PIVlab GUI computes or shows.
The GUI is driven through 16 scripted scenarios (pairwise and time-resolved images, FFT / DCC /
ensemble / optical flow, serial and parallel, ROI, masks, background subtraction, validation
filters, calibration with flipped axes, all derived quantities, smoothing, temporal statistics,
about 30 display settings, session and settings save / load, video import, camera lens
undistortion and rectification, multi-page TIFF files). Every number is stored, and a
screenshot of the PIVlab window is taken at the interesting points.

## Usage (in MATLAB, from the PIVlab folder)

```matlab
addpath unittests/parity
parity_check            % working copy vs. HEAD (about 30 minutes)
parity_check("v3.13")   % working copy vs. another revision
```

`parity_check` checks the reference revision out into a temporary git worktree, runs
`parity_run` for both versions in separate MATLAB processes (`matlab -batch`), and compares:

* all numbers with `isequaln` (results, derived maps, calibration, exports, GUI control states,
  the data of every drawn graphics object),
* all screenshots pixel by pixel (rendering is deterministic on one computer),
* runtimes of the analyses (reported, not compared).

With `API=true` (default) it also checks that the `pivlab.*` command-line functions give
bit-identical results and graphics as the reference GUI (`api_vs_gui`, `api_vs_gui_more`,
`api_display_vs_gui`).

Single steps:

```matlab
parity_run(outdir)                    % run the scenarios of the working copy
parity_run(outdir, {'display_variants'}, root)   % selected scenarios, other PIVlab folder
parity_compare(dirA, dirB)            % compare two runs
```

Notes

* Run the scenarios in a fresh MATLAB without an open PIVlab window.
* PIVlab stores preferences (MATLAB preferences of the group `PIVlab`; PIVlab 3.x: the file
  `PIVlab_settings_default.mat`) and creates the LIC MEX file (older versions
  also the wOFV filter matrices) while the scenarios run. `parity_run` starts without the preferences and restores / removes all of it
  afterwards.
* Session and settings files of PIVlab 3.x cannot be read by PIVlab 4: comparing with a 3.x
  reference, `api_vs_gui_more` skips the part that reads the files saved by the reference GUI.
* `mocks/` contains `uigetfile` / `uiputfile` replacements for the file dialogs, `mocks_video/`
  a `uiwait` replacement that fills in the video import dialog. These folders are only on the path
  while `parity_run` (resp. its video scenario) runs.
* Optical flow is not part of the API comparison: in versions before the new optical flow, the GUI's wOFV
  loop did not use the correct per-image intensity stretch.
