/*
 * search-index.js — Client-side search records (no server / no fetch needed).
 *
 * Each record describes one page or one section of a page:
 *   { title, href, hash, section, text }
 *     title   — heading shown in the results list
 *     href    — page path relative to the manual root (e.g. "pages/masking.html")
 *     hash    — optional in-page anchor id (jumps straight to the section)
 *     section — the sidebar group it belongs to (shown as context)
 *     text    — searchable body keywords
 *
 * You can maintain this by hand, or regenerate it with tools/build_search_index.mjs
 * after adding pages.  It is loaded as a plain <script>, so search works even
 * when the site is opened directly from disk (file://).
 */
window.MANUAL_SEARCH = [
  {
    title: "Introduction",
    href: "index.html",
    section: "Getting started",
    text: "welcome pivlab manual particle image velocimetry overview navigation getting started"
  },
  {
    title: "The five-stage mindset",
    href: "pages/best-practices.html", hash: "mindset",
    section: "Best practices",
    text: "five stage mindset workflow acquire images choose parameters configure analysis validate interpret troubleshoot"
  },
  {
    title: "Particle seeding & image quality",
    href: "pages/best-practices.html", hash: "seeding",
    section: "Best practices",
    text: "particle seeding image quality optical contrast homogeneous distribution density laser sheet illumination"
  },
  {
    title: "Diagnose before you tune",
    href: "pages/best-practices.html", hash: "diagnose",
    section: "Best practices",
    text: "diagnose checklist particles visible illumination reflections laser sheet thickness seeding compression artifacts"
  },
  {
    title: "Troubleshooting by symptom",
    href: "pages/best-practices.html", hash: "troubleshooting",
    section: "Best practices",
    text: "troubleshooting symptom noisy vectors interpolated random spurious unrealistic velocities correlation fails batch"
  },
  {
    title: "The interface & workflow",
    href: "pages/interface.html", hash: "layout",
    section: "Getting started",
    text: "interface layout window menu bar settings panel image display workflow left to right order basic advanced mode"
  },
  {
    title: "The Tools panel (frame slider, zoom, pan, current point)",
    href: "pages/interface.html", hash: "tools",
    section: "Getting started",
    text: "tools panel frame slider toggle images zoom pan parallel processing current point readout u v x y quick access progress bar"
  },
  {
    title: "Mouse and coordinate conventions",
    href: "pages/interface.html", hash: "conventions",
    section: "Getting started",
    text: "left mouse button right mouse button coordinate system origin top left u v horizontal vertical"
  },
  {
    title: "Sessions — new session and Reset PIVlab GUI",
    href: "pages/sessions.html", hash: "new",
    section: "Getting started",
    text: "new session input data panel reset pivlab gui reset button start again defaults clear everything"
  },
  {
    title: "Sessions — importing images",
    href: "pages/sessions.html", hash: "importing",
    section: "Getting started",
    text: "import images sequencing style time resolved pairwise reference add import dialog file browser filter wildcard recent folders preview stereo camera 1 camera 2"
  },
  {
    title: "Sessions vs. settings",
    href: "pages/sessions.html", hash: "vs",
    section: "Getting started",
    text: "session settings difference save load PIVlab session PIVlab settings resume reuse configuration"
  },
  {
    title: "Saving and loading a session",
    href: "pages/sessions.html", hash: "session-saveload",
    section: "Getting started",
    text: "save session load session PIVlab_session.mat resume project"
  },
  {
    title: "Saving and loading settings",
    href: "pages/sessions.html", hash: "settings-saveload",
    section: "Getting started",
    text: "save settings load settings PIVlab_set default settings reusable configuration"
  },
  {
    title: "Image pre-processing — CLAHE",
    href: "pages/preprocessing.html", hash: "clahe",
    section: "Image settings",
    text: "clahe contrast limited adaptive histogram equalization window size enhance contrast"
  },
  {
    title: "Image pre-processing — special-case filters",
    href: "pages/preprocessing.html", hash: "specialcases",
    section: "Image settings",
    text: "highpass intensity capping wiener2 denoise low pass kernel size noise reflections glare"
  },
  {
    title: "Auto contrast stretch",
    href: "pages/preprocessing.html", hash: "autocontrast",
    section: "Image settings",
    text: "auto contrast stretch histogram minimum maximum 16-bit images intensity"
  },
  {
    title: "Background subtraction",
    href: "pages/preprocessing.html", hash: "background",
    section: "Image settings",
    text: "background subtraction average intensity minimum intensity view save load background image"
  },
  {
    title: "Tips & tricks: preprocessing isn't a fix-all",
    href: "pages/preprocessing.html", hash: "tips",
    section: "Image settings",
    text: "preprocessing tips start simple one filter at a time compare processed unprocessed changes velocities not cosmetic"
  },
  {
    title: "Region of interest (ROI) — setting a ROI",
    href: "pages/roi.html", hash: "drawing",
    section: "Image settings",
    text: "region of interest roi select rectangle crop x y width height draw"
  },
  {
    title: "ROI vs. masking",
    href: "pages/roi.html", hash: "vs-masking",
    section: "Image settings",
    text: "roi vs masking difference rectangle crop nan per frame combine"
  },
  {
    title: "Choosing a PIV algorithm",
    href: "pages/piv-settings.html", hash: "algorithm",
    section: "Analysis",
    text: "algorithm multipass fft window deformation ensemble dcc direct cross correlation optical flow wofv wavelet which to use"
  },
  {
    title: "Multipass FFT window deformation & Ensemble",
    href: "pages/piv-settings.html", hash: "fft-ensemble",
    section: "Analysis",
    text: "interrogation area step pass 1 2 3 4 overlap percentage multipass ensemble"
  },
  {
    title: "Single pass direct cross-correlation (DCC)",
    href: "pages/piv-settings.html", hash: "dcc",
    section: "Analysis",
    text: "dcc direct cross correlation single pass"
  },
  {
    title: "Optical flow (wOFV) settings",
    href: "pages/piv-settings.html", hash: "wofv",
    section: "Analysis",
    text: "optical flow wofv wavelet parallel patches median filter pyramid levels smoothness eta vector density one vector per pixel"
  },
  {
    title: "FFT + adaptive least squares matching",
    href: "pages/piv-settings.html", hash: "lsm",
    section: "Analysis",
    text: "least squares matching lsm adaptive window size graphics card gpu nvidia cuda accurate gradients references literature"
  },
  {
    title: "Sub-pixel estimation, robustness, uncertainty",
    href: "pages/piv-settings.html", hash: "shared",
    section: "Analysis",
    text: "sub-pixel estimator gauss disable auto-correlation correlation robustness estimate uncertainty sciacchitano"
  },
  {
    title: "Balancing particle count and displacement",
    href: "pages/piv-settings.html", hash: "particles-vs-resolution",
    section: "Analysis",
    text: "interrogation area particles per ia displacement pixels resolution tips choosing suitable"
  },
  {
    title: "How multi-pass deformation changes the rules",
    href: "pages/piv-settings.html", hash: "multipass-changes-rules",
    section: "Analysis",
    text: "quarter rule 1/4 rule multi-pass window deformation pass 1 robustness noise bias"
  },
  {
    title: "A practical interrogation-area starting workflow",
    href: "pages/piv-settings.html", hash: "starting-workflow",
    section: "Analysis",
    text: "starting workflow interrogation area displacement pass 1 subsequent passes particle count noisy resolution"
  },
  {
    title: "When not to fix it with interrogation area size",
    href: "pages/piv-settings.html", hash: "dont-fix-with-ia",
    section: "Analysis",
    text: "don't tune around bad image seeding compression laser sheet illumination suggest settings problematic image data warning"
  },
  {
    title: "Choosing Δt together with the interrogation area",
    href: "pages/piv-settings.html", hash: "choosing-dt",
    section: "Analysis",
    text: "time step delta t dt displacement pixels tools panel current point click vector tune"
  },
  {
    title: "Analyzing current frame vs. all frames",
    href: "pages/analyze.html", hash: "running",
    section: "Analysis",
    text: "analyze current frame all frames ensemble start ensemble analysis run"
  },
  {
    title: "Tracking and cancelling an analysis",
    href: "pages/analyze.html", hash: "progress",
    section: "Analysis",
    text: "progress cancel refresh display frame progress total progress time left parallel"
  },
  {
    title: "Clearing results",
    href: "pages/analyze.html", hash: "clear",
    section: "Analysis",
    text: "clear all results reset re-run derived parameters"
  },
  {
    title: "Speed",
    href: "pages/speed.html", hash: "checklist",
    section: "Analysis",
    text: "speed fast slow faster performance how long duration optimize highest speed checklist uncompressed tiff"
  },
  {
    title: "Speed — compiled Rust and MATLAB versions",
    href: "pages/speed.html", hash: "versions",
    section: "Analysis",
    text: "compiled rust matlab version avx2 windows mac linux matlab online platform requirements which algorithm processor graphics card"
  },
  {
    title: "Speed — graphics card",
    href: "pages/speed.html", hash: "graphics-card",
    section: "Analysis",
    text: "graphics card gpu vulkan cuda nvidia amd intel graphics memory never use the graphics card"
  },
  {
    title: "Speed — parallel processing and number of workers",
    href: "pages/speed.html", hash: "workers",
    section: "Analysis",
    text: "parallel processing pool number of workers cores cpu ram memory per worker parallel computing toolbox"
  },
  {
    title: "Speed test",
    href: "pages/speed.html", hash: "speed-test",
    section: "Analysis",
    text: "speed test benchmark measure image pairs per second recommended number of workers preferences"
  },
  {
    title: "Speed — large images in parts",
    href: "pages/speed.html", hash: "large-images",
    section: "Analysis",
    text: "large images split parts tiles patches overlap megapixels graphics memory same vectors"
  },
  {
    title: "Speed — measured numbers",
    href: "pages/speed.html", hash: "numbers",
    section: "Analysis",
    text: "benchmark image pairs per second vectors per second megapixels rtx i9"
  },
  {
    title: "Which computer should I buy for PIV?",
    href: "pages/speed.html", hash: "computer",
    section: "Analysis",
    text: "computer pc laptop workstation buy recommendation hardware requirements graphics card processor cores ram memory nvme ssd"
  },
  {
    title: "Export — still image or animation",
    href: "pages/export.html", hash: "image",
    section: "Data",
    text: "export still image animation png jpg pdf matlab figure avi mpeg4 video quality fps frames per second image size resolution"
  },
  {
    title: "Export — text file (ASCII)",
    href: "pages/export.html", hash: "ascii",
    section: "Data",
    text: "ascii text file export delimiter comma tab space add file information column headers derivatives"
  },
  {
    title: "Export — MAT file",
    href: "pages/export.html", hash: "mat",
    section: "Data",
    text: "mat file matlab export vorticity magnitude divergence q criterion shear strain vector angle correlation coefficient"
  },
  {
    title: "Export — Tecplot file",
    href: "pages/export.html", hash: "tecplot",
    section: "Data",
    text: "tecplot export derivatives save current frame all frames"
  },
  {
    title: "Export — Paraview binary VTK",
    href: "pages/export.html", hash: "paraview",
    section: "Data",
    text: "paraview vtk export binary save current frame all frames"
  },
  {
    title: "Export — all results to Matlab workspace",
    href: "pages/export.html", hash: "workspace",
    section: "Data",
    text: "workspace export assignin base variables x y u v original filtered smoothed uncertainty map"
  },
  {
    title: "Keyboard shortcuts",
    href: "pages/shortcuts.html", hash: "top",
    section: "Reference",
    text: "keyboard shortcuts ctrl shift n o i e k s w u a v f z d r m t p q b g h 1 2 accelerator hotkey key combination masking camera switch stereo import"
  },
  {
    title: "Setting up a ChArUco marker board",
    href: "pages/camera-calibration.html", hash: "markerboard",
    section: "Image settings",
    text: "charuco marker board rows columns checker size origin color guess parameters generate board axes x y z coordinate system"
  },
  {
    title: "Choosing the checker size",
    href: "pages/camera-calibration.html", hash: "checker-size",
    section: "Image settings",
    text: "charuco checker size marker pixels field of view board fills image corners detection limitations 2000 checkers maximum blur noise"
  },
  {
    title: "Camera calibration (lens undistortion)",
    href: "pages/camera-calibration.html", hash: "calibration",
    section: "Image settings",
    text: "camera calibration lens undistortion scheimpflug tilt angle tilted sensor estimate parameters reprojection error black borders"
  },
  {
    title: "Image rectification",
    href: "pages/camera-calibration.html", hash: "rectification",
    section: "Image settings",
    text: "image rectification alignment laser sheet target coordinate system upscaling"
  },
  {
    title: "Velocity limits (scatter plot validation)",
    href: "pages/validation-velocity.html", hash: "limits",
    section: "Validation",
    text: "velocity limits rectangle freehand auto scatter plot u v outliers cluster display all frames"
  },
  {
    title: "Statistical validation filters",
    href: "pages/validation-velocity.html", hash: "statistical",
    section: "Validation",
    text: "standard deviation filter local median filter westerweel scarano magnitude notch filter threshold"
  },
  {
    title: "Manually rejecting vectors",
    href: "pages/validation-velocity.html", hash: "manual",
    section: "Validation",
    text: "manually reject vector click base discard"
  },
  {
    title: "Interpolating missing vectors",
    href: "pages/validation-velocity.html", hash: "interpolate",
    section: "Validation",
    text: "interpolate missing data orange vectors gaps"
  },
  {
    title: "Tuning strategy: isolate, then combine",
    href: "pages/validation-velocity.html", hash: "tuning",
    section: "Validation",
    text: "tuning strategy isolate one filter at a time test different frames combine threshold dataset"
  },
  {
    title: "Valid detection probability & vector colors",
    href: "pages/validation-velocity.html", hash: "reading",
    section: "Validation",
    text: "valid detection probability vdp green cyan orange vector color legend"
  },
  {
    title: "Image-based validation filters",
    href: "pages/validation-image.html", hash: "top",
    section: "Validation",
    text: "image based validation filter low contrast bright objects correlation coefficient filter threshold suggest threshold"
  },
  {
    title: "Stereo-based validation filters (residual, median of w, w limits)",
    href: "pages/validation-stereo.html", hash: "top",
    section: "Validation",
    text: "stereo based validation stereo-piv reconstruction residual filter threshold dirt object local median filter w out-of-plane outliers w limits w min w max both cameras"
  },
  {
    title: "Selecting W limits with the w histogram (stereo-based validation)",
    href: "pages/validation-stereo.html", hash: "w-limits",
    section: "Validation",
    text: "w limits select auto histogram w out-of-plane range drag main peak outliers display all frames in histogram w min w max"
  },
  {
    title: "Residual map (stereo-based validation)",
    href: "pages/validation-stereo.html", hash: "residual-map",
    section: "Validation",
    text: "show residual map reconstruction residual threshold solid colour removed vectors magenta colour scale"
  },
  {
    title: "Setting the calibration scale",
    href: "pages/spatial-calibration.html", hash: "scaling",
    section: "Spatial calibration",
    text: "reference length pixels real distance mm time step ms displacement velocity calibration"
  },
  {
    title: "Axis directions and origin offset",
    href: "pages/spatial-calibration.html", hash: "offsets",
    section: "Spatial calibration",
    text: "x axis direction y axis direction offset origin coordinate system right-handed z axis bottom left top right"
  },
  {
    title: "Derived flow parameters (vorticity, divergence, Q criterion, …)",
    href: "pages/derive-spatial.html", hash: "parameter",
    section: "Plot & post-processing",
    text: "derive parameters vorticity magnitude divergence q criterion shear rate strain rate line integral convolution lic vector direction correlation coefficient uncertainty display parameter"
  },
  {
    title: "How each parameter is computed (equations)",
    href: "pages/derive-spatial.html", hash: "equations",
    section: "Plot & post-processing",
    text: "equation equations formula formulas definition how computed calculated math derivative partial derivative gradient calibrated grid units"
  },
  {
    title: "Equations: magnitude, u, v and vector direction",
    href: "pages/derive-spatial.html", hash: "eq-velocity",
    section: "Plot & post-processing",
    text: "magnitude equation speed vector length u component v component vector direction angle atan2 atan2d degrees clockwise counter-clockwise orientation zero degrees points right axis direction"
  },
  {
    title: "Equations: vorticity, divergence, shear, strain, Q criterion",
    href: "pages/derive-spatial.html", hash: "eq-gradient",
    section: "Plot & post-processing",
    text: "vorticity equation curl sign convention divergence equation shear rate rate-of-strain tensor magnitude simple strain rate q criterion vortex identification rotation strain gradient matlab"
  },
  {
    title: "Equations: correlation coefficient, uncertainty and LIC",
    href: "pages/derive-spatial.html", hash: "eq-analysis",
    section: "Plot & post-processing",
    text: "correlation coefficient pearson deformed interrogation window last pass uncertainty particle image disparity sciacchitano wieneke scarano image matching line integral convolution lic cabral leedom reference citation"
  },
  {
    title: "Data smoothing (2D, temporal)",
    href: "pages/derive-spatial.html", hash: "smoothing",
    section: "Plot & post-processing",
    text: "data smoothing 2d time moving average smoothn damien garcia temporal window bartlett smoothing before derivatives noise amplification"
  },
  {
    title: "Subtracting a background flow",
    href: "pages/derive-spatial.html", hash: "subtract",
    section: "Plot & post-processing",
    text: "subtract flow mean u mean v highpass vector field background flow convection velocity"
  },
  {
    title: "Colormap limits and display",
    href: "pages/derive-spatial.html", hash: "colormap",
    section: "Plot & post-processing",
    text: "colormap limits autoscale min max extrapolate border spring inpainting video rendering"
  },
  {
    title: "Vector appearance (scale, width, density)",
    href: "pages/plot-appearance.html", hash: "vectors",
    section: "Plot & post-processing",
    text: "vector scale width nth vector hide vectors uniform scale power law vector scale autoscale"
  },
  {
    title: "Vector colors",
    href: "pages/plot-appearance.html", hash: "colors",
    section: "Plot & post-processing",
    text: "vector colors valid second peak replaced interpolated derivatives mask transparency"
  },
  {
    title: "Coloring vectors by velocity magnitude",
    href: "pages/plot-appearance.html", hash: "magnitude",
    section: "Plot & post-processing",
    text: "magnitude colored vectors colour by speed velocity magnitude colormap colorbar rainbow arrows uniform vector scale combine calibrated m/s px/frame"
  },
  {
    title: "Derived-parameter colormap",
    href: "pages/plot-appearance.html", hash: "derived-appearance",
    section: "Plot & post-processing",
    text: "colormap opacity parula jet hsv hot cool colormap steps image interpolation bilinear bicubic"
  },
  {
    title: "Color legend / colorbar",
    href: "pages/plot-appearance.html", hash: "colorbar",
    section: "Plot & post-processing",
    text: "colorbar show position numeric format scientific notation"
  },
  {
    title: "Reference vector",
    href: "pages/plot-appearance.html", hash: "reference",
    section: "Plot & post-processing",
    text: "reference vector scale position corner"
  },
  {
    title: "Drawing a poly-line or circle to extract data",
    href: "pages/extract-polyline.html", hash: "drawing",
    section: "Extractions",
    text: "poly-line polyline circle circle series tangent velocity draw save coords load coords"
  },
  {
    title: "Tangent and normal velocity along a line",
    href: "pages/extract-polyline.html", hash: "extracting",
    section: "Extractions",
    text: "tangent velocity normal velocity component parallel perpendicular line circle flux flow rate across control surface vortex swirl"
  },
  {
    title: "Extracting the average over an area",
    href: "pages/extract-area.html", hash: "extracting",
    section: "Extractions",
    text: "extract area average rectangle polygon circle circle series calculate results"
  },
  {
    title: "Velocity histogram (and peak locking)",
    href: "pages/statistics.html", hash: "histogram",
    section: "Statistics",
    text: "histogram u velocity v velocity magnitude sub-pixels bins peak locking bias"
  },
  {
    title: "Statistics of stereo-PIV results (w, 3D scatter plot)",
    href: "pages/statistics.html", hash: "stereo",
    section: "Statistics",
    text: "stereo w velocity mean min max std standard deviation 3D magnitude scatter plot u v w sub-pixels camera"
  },
  {
    title: "Extracting w along a line or from an area (stereo-PIV)",
    href: "pages/stereo-piv.html", hash: "w",
    section: "Extractions",
    text: "stereo w component poly-line area extraction 3D magnitude click vector info"
  },
  {
    title: "Stereo-PIV analysis (2D3C)",
    href: "pages/stereo-piv.html", hash: "top",
    section: "Stereo-PIV (2D3C)",
    text: "stereo piv analysis two cameras 2d3c three components w out-of-plane import stereo images import images of two cameras multicam multi-camera camera switch lens calibration board image load target image stereo calibration disparity correction remaining disparity reconstruction residual colour bar coordinate system x y z u v w tilted sensor check analysis rectified board stereo-piv panel stereo-piv / stitching panel compute stereo / 3d alignment checklist export w column vtk tecplot ascii mat w component 3d magnitude mean tke"
  },
  {
    title: "Stereo-PIV: set-up and recording",
    href: "pages/stereo-setup.html", hash: "top",
    section: "Stereo-PIV (2D3C)",
    text: "stereo piv set-up setup experiment recording two cameras laser camera arrangement angle opposite sides same side forward scatter backward scatter particle brightness transparent board mirrored scheimpflug adapter focus sharpness overlay charuco board lens calibration images measurement plane overlap field of view light sheet alignment board images laser off normal lighting snapshot particle images synchronized order of the steps"
  },
  {
    title: "Stereo-PIV: the light sheet is the measurement plane",
    href: "pages/stereo-setup.html", hash: "sheet",
    section: "Stereo-PIV (2D3C)",
    text: "light sheet measurement plane position thickness align laser sheet optics where to measure visible plane"
  },
  {
    title: "Stereo-PIV: board in the sheet, focus and overlap",
    href: "pages/stereo-setup.html", hash: "focus",
    section: "Stereo-PIV (2D3C)",
    text: "board in the light sheet focus scheimpflug tilt whole board sharp sharpness overlay aim the cameras views overlap measurement area dashed frame charuco board"
  },
  {
    title: "Stereo-PIV: the calibration images",
    href: "pages/stereo-setup.html", hash: "calibration-images",
    section: "Stereo-PIV (2D3C)",
    text: "calibration images board image in the light sheet one per camera laser off normal lighting snapshot lens calibration many positions tilts whole image window water remove the board cameras must not move"
  },
  {
    title: "Stitched field of view: two cameras side by side",
    href: "pages/stitched-fov.html", hash: "top",
    section: "Stitched field of view (2D2C)",
    text: "stitched field of view stitching image mosaic larger field of view bigger measurement area two cameras side by side multicam multi-camera combined image one image seam overlap u and v 2d2c normal 2d analysis combinecameras"
  },
  {
    title: "Stereo-PIV or stitching: how PIVlab decides",
    href: "pages/stitched-fov.html", hash: "when",
    section: "Stitched field of view (2D2C)",
    text: "stereo or stitching automatic choice overlap 50 percent angle 10 degrees nearly parallel cameras no overlap stitched field of view u v report reason 3d alignment"
  },
  {
    title: "Stitching two cameras into one image",
    href: "pages/stitched-fov.html", hash: "combine",
    section: "Stitched field of view (2D2C)",
    text: "stitch two cameras one larger image seam middle of the overlap camera switch disappears spatial calibration time step region of interest lens undistortion rectification masks background results reset compute stereo 3d alignment"
  },
  {
    title: "Light sheet position at the seam (stitched field of view)",
    href: "pages/stitched-fov.html", hash: "seam",
    section: "Stitched field of view (2D2C)",
    text: "measure disparity overlap light sheet position offset tilt board plane cameras match at the seam rms maximum pixels narrow overlap warning"
  },
  {
    title: "Two cameras side by side: stitched field of view (recording)",
    href: "pages/capture.html", hash: "stitched",
    section: "Image acquisition",
    text: "record two cameras side by side stitched field of view stitching larger field of view overlap live image board reaches into both views snapshot stereo acquisition"
  },
  {
    title: "Phase averaging and frame selection for temporal derivation",
    href: "pages/derive-temporal.html", hash: "selecting",
    section: "Plot & post-processing",
    text: "frames to process phase average append replace mean sum"
  },
  {
    title: "Turbulence statistics: standard deviation, TKE, Reynolds stress",
    href: "pages/turbulence.html",
    section: "Plot & post-processing",
    text: "turbulence statistics standard deviation stdev rms fluctuations tke turbulent kinetic energy reynolds shear stress u'v' turbulence intensity reference velocity variance covariance"
  },
  {
    title: "Phase average of periodic (harmonic) flow",
    href: "pages/derive-temporal.html", hash: "phase-average",
    section: "Plot & post-processing",
    text: "phase mean periodic harmonic flow frames per period oscillation cycle flapping wing pulsating jet calculate phase mean"
  },
  {
    title: "Drawing streamlines, rakes and streamslices",
    href: "pages/streamlines.html", hash: "drawing",
    section: "Plot & post-processing",
    text: "streamlines draw rake streamslice hold delete color line width"
  },
  {
    title: "Measuring distance and angle",
    href: "pages/markers.html", hash: "distance",
    section: "Plot & post-processing",
    text: "measure distance angle draw line delta x delta y length degrees horizontal vertical"
  },
  {
    title: "Placing persistent markers",
    href: "pages/markers.html", hash: "markers",
    section: "Plot & post-processing",
    text: "markers set markers clear hold markers display markers persistent point highlight"
  },
  {
    title: "Correlation matrices",
    href: "pages/correlation-matrices.html", hash: "top",
    section: "Plot & post-processing",
    text: "correlation matrices retrieve click vector passes diagnostic peak noisy stereo camera"
  },
  {
    title: "Second monitor display (experimental)",
    href: "pages/second-monitor.html", hash: "top",
    section: "Plot & post-processing",
    text: "second monitor display experimental full screen presentation dual display"
  },
  {
    title: "Particle image generator: setup (simple, one camera, stereo)",
    href: "pages/synthetic-images.html", hash: "setup",
    section: "Synthetic images",
    text: "particle image generator simple setup one camera straight on pixel size lens distortion stereo two cameras charuco board 3d preview camera position calibration overlay synthetic recording"
  },
  {
    title: "Synthetic image particle settings",
    href: "pages/synthetic-images.html", hash: "general",
    section: "Synthetic images",
    text: "particle image generation particles per pixel diameter sheet thickness noise out-of-plane image pairs calibration images"
  },
  {
    title: "Flow field types (Rankine, Oseen, sphere wake, free jet)",
    href: "pages/synthetic-images.html", hash: "flowtype",
    section: "Synthetic images",
    text: "rankine vortex hamel oseen vortex pair uniform displacement rotation membrane sphere wake free jet 3d flow simulation time series ground truth ground-truth"
  },
  {
    title: "Capturing images: connecting the equipment",
    href: "pages/capture.html", hash: "setup",
    section: "Image acquisition",
    text: "connect camera laser synchronizer cable usb safety interlock door switch power supply wireless link dongle tripod setup"
  },
  {
    title: "Capturing images: synchronizer and laser settings",
    href: "pages/capture.html", hash: "sync",
    section: "Image acquisition",
    text: "synchronizer control frame rate pulse distance laser energy pulse length timing graph low energy mode alignment toggle laser trigger mode external trigger devices seeding generator com port connect"
  },
  {
    title: "Capturing images: camera settings and live image",
    href: "pages/capture.html", hash: "camera",
    section: "Image acquisition",
    text: "camera settings binning roi lens autofocus setup bit depth gain sharpness particle image diameter edge width blur scheimpflug overlay grid calibration charuco live image exposure start snapshot save focus"
  },
  {
    title: "Capturing images: Sharpness overlay (focusing)",
    href: "pages/capture.html", hash: "focusing",
    section: "Image acquisition",
    text: "sharpness overlay focus focusing blur bars white mark best value left centre right third scheimpflug adapter aperture"
  },
  {
    title: "Capturing images: Calibration overlay (live ChArUco detection)",
    href: "pages/capture.html", hash: "calibration-overlay",
    section: "Image acquisition",
    text: "calibration overlay live charuco detection markers yellow outline percentage qr code board parameters automatic snapshot steady shaking new existing position camera position orientation yaw pitch roll seen from behind transparent board overlap"
  },
  {
    title: "Capturing images: recording the image pairs",
    href: "pages/capture.html", hash: "capture",
    section: "Image acquisition",
    text: "capture piv images save image amount ram red start abort discard recording loaded into session project folder"
  },
  {
    title: "Capturing images: live displacement in the PIV preview",
    href: "pages/capture.html", hash: "live-displacement",
    section: "Image acquisition",
    text: "displacement live real time realtime vectors arrows piv preview pulse distance hint fastest flow reduce increase optocam mean minimum maximum standard deviation"
  },
  {
    title: "A recording from start to finish",
    href: "pages/capture.html", hash: "recording",
    section: "Image acquisition",
    text: "recording workflow step by step project path configuration frame rate focus autofocus pulse distance laser energy save image amount start check data"
  },
  {
    title: "Pulse distance and frame straddling",
    href: "pages/capture.html", hash: "dt",
    section: "Image acquisition",
    text: "pulse distance interframe time delta t displacement interrogation area pulse length motion blur streak signal to noise timing graph plan without hardware"
  },
  {
    title: "How frame straddling works",
    href: "pages/capture.html", hash: "straddling",
    section: "Image acquisition",
    text: "frame straddling consecutive frames laser pulse end of exposure beginning of next frame boundary decoupled from frame rate maximum velocity double shutter readout minimum interframe limit red field timing graph"
  },
  {
    title: "Capturing images: stereo acquisition with two cameras",
    href: "pages/capture.html", hash: "stereo",
    section: "Image acquisition",
    text: "stereo acquisition two cameras record stereo-piv capture y-cable camera 1 camera 2 swap cameras serial number side by side live image charuco board snapshot cam1 cam2 overlap align cameras dashed frame"
  },
  {
    title: "Trying capture with just a webcam",
    href: "pages/capture.html", hash: "webcam",
    section: "Image acquisition",
    text: "webcam demo no synchronizer usb webcam support package no hardware required try capture"
  },
  {
    title: "Masking — overview",
    href: "pages/masking.html", hash: "top",
    section: "Image settings",
    text: "masking exclude regions walls objects glare reflections nan analysis image masking panel"
  },
  {
    title: "Opening the masking panel",
    href: "pages/masking.html", hash: "opening",
    section: "Image settings",
    text: "open masking image settings define masks exclude regions menu panel navigate"
  },
  {
    title: "Mode and Capabilities",
    href: "pages/masking.html", hash: "mode",
    section: "Image settings",
    text: "edit mask preview mask basic expert mode capabilities dropdown"
  },
  {
    title: "Drawing a mask",
    href: "pages/masking.html", hash: "drawing",
    section: "Image settings",
    text: "draw mask free hand assisted circle rectangle polygon left click right click shape rod cylinder"
  },
  {
    title: "Applying a mask to several frames",
    href: "pages/masking.html", hash: "frames",
    section: "Image settings",
    text: "copy mask to frames range 1:end clear masks in frames multiple frames time resolved"
  },
  {
    title: "Overlapping masks — keeping only a region",
    href: "pages/masking.html", hash: "overlapping",
    section: "Image settings",
    text: "overlapping masks overlap even odd xor cancel hole mask everything except region keep only centre middle inverse invert union combine"
  },
  {
    title: "Editing, removing and combining masks",
    href: "pages/masking.html", hash: "editing",
    section: "Image settings",
    text: "shrink grow simplify subdivide optimize combine delete edit modify mask union merge"
  },
  {
    title: "Automatic masks (Expert mode)",
    href: "pages/masking.html", hash: "automatic",
    section: "Image settings",
    text: "automatic mask expert bright area dark area low contrast threshold median filter morphology preview make mask for all frames"
  },
  {
    title: "Saving, loading and importing masks",
    href: "pages/masking.html", hash: "saveload",
    section: "Image settings",
    text: "save all masks load masks import pixel mask binary image reuse mat file"
  },
  {
    title: "Command line (API)",
    href: "pages/command-line.html",
    section: "Data",
    text: "command line api script batch pivlab package readImages preprocess analyze filter toMetric derive temporal display saveSession loadSession loadSettings defaults automation without gui"
  },
  {
    title: "Command line — settings from sessions",
    href: "pages/command-line.html", hash: "settings",
    section: "Data",
    text: "loadSettings settings file session reuse batch processing settings struct defaults name value arguments"
  },
  {
    title: "Command line — result struct",
    href: "pages/command-line.html", hash: "results",
    section: "Data",
    text: "result struct x y u v typevector correlation map derived pixel units metric units edit change values by hand"
  },
  {
    title: "Command line — useful options",
    href: "pages/command-line.html", hash: "options",
    section: "Data",
    text: "verbose quiet progress messages none roi mask velocity limits freehand outline VelocityLimitsFreehand units warning options without effect"
  },
  {
    title: "Command line — stitched field of view",
    href: "pages/command-line.html", hash: "stitched",
    section: "Data",
    text: "script api pivlab.combinecameras combine cameras stitch stitched field of view two cameras side by side one image set seam sheet option disparity fov_calib fov_report roi none"
  },
  {
    title: "Command line — stereo-PIV",
    href: "pages/command-line.html", hash: "stereo",
    section: "Data",
    text: "stereo piv script api pivlab.stereo two cameras w out-of-plane charuco board disparity residual stereo session 2d3c three components"
  },
  {
    title: "Command line — camera calibration",
    href: "pages/command-line.html", hash: "camera",
    section: "Data",
    text: "camera calibration lens undistortion distortion rectification script api preprocess Camera CameraView Rectification cameraParameters session camera parameters file valid same full"
  }
];
