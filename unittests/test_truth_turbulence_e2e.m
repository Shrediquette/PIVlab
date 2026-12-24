function tests = test_truth_turbulence_e2e
%TEST_TRUTH_TURBULENCE_E2E Turbulence statistics of synthetic particle images with known turbulence, through
%   the whole chain: images -> pivlab.analyze / pivlab.stereo -> pivlab.filter -> pivlab.toMetric ->
%   pivlab.turbulence. No PIVlab window.
%   2D: shear layer with random fluctuations (Gaussian, u' and v' correlated, intensity varies across the
%   layer). The result is compared with the statistics of the true displacement fields at the vector
%   positions, so the deviation is the PIV error, not the limited number of images.
%   Stereo-PIV: known fluctuations of u, v and w, all correlated, added to a vortex with a jet.
%   What PIV cannot resolve is checked too, as documentation (study of 2026-12-23 with 150 pairs, 32 px
%   windows): structures of 4 windows and more: TKE -1 %, u'v' -3 %; 2 windows: TKE -40 %; 1 window: lost.
%   The exact formulas, all calibrations and signs: test_truth_turbulence.
%   Run with: run_pivlab_tests('test_truth_turbulence_e2e')
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
helper_setup_once(testCase);
end

function teardownOnce(testCase)
helper_teardown_once(testCase);
end

function setup(testCase)
helper_truth_log(testCase, 'start');
end

function teardown(testCase)
helper_truth_log(testCase, 'end');
end

function test_shear_layer(testCase)
% large structures (256 to 512 px, window 32 px), clean images: all quantities, calibrated, x right, y up
[res, T] = shear_layer(testCase, 40, [256 512], 1, 0);
[measured, truth, inner] = statistics(res, T);
testCase.verifyEqual(mean(measured.tke(inner)), mean(truth.tke(inner)), 'RelTol', 0.04, 'TKE');
testCase.verifyEqual(mean(measured.stdev_u(inner)), mean(truth.stdev_u(inner)), 'RelTol', 0.03, 'STDEV of u');
testCase.verifyEqual(mean(measured.stdev_v(inner)), mean(truth.stdev_v(inner)), 'RelTol', 0.03, 'STDEV of v');
testCase.verifyEqual(mean(measured.reynolds_uv(inner)), mean(truth.reynolds_uv(inner)), 'RelTol', 0.06, 'Reynolds shear stress');
testCase.verifyEqual(median(measured.turbulence_intensity(inner)), median(truth.turbulence_intensity(inner)), 'RelTol', 0.04, 'turbulence intensity');
% not only the mean: the maps have the same shape
names = fieldnames(measured);
for k = 1:numel(names)
    c = corrcoef(measured.(names{k})(inner), truth.(names{k})(inner));
    testCase.verifyGreaterThan(c(1, 2), 0.97, [names{k} ': correlation with the true map']);
end
% the sign: u and v (upward) fluctuate in phase in this flow (in pixels, v downward, in antiphase)
testCase.verifyGreaterThan(mean(measured.reynolds_uv(inner)), 0);
end

function test_sub_pixel_fluctuations(testCase)
% fluctuations far below 1 px at a mean displacement of 0.5 px, where a sub-pixel bias changes them most
% (until 2026-12-23 the standard correlation robustness gave 10 % too little, see dev_notes/subpixel_bias.md)
robustness = ["standard", "high"];
for k = 1:2
    [res, T] = shear_layer(testCase, 30, [256 512], 0.2, 0, robustness(k));
    [measured, truth, inner] = statistics(res, T);
    testCase.verifyEqual(mean(measured.stdev_v(inner)), mean(truth.stdev_v(inner)), 'RelTol', 0.04, ...
        "STDEV of v, correlation robustness " + robustness(k));
end
end

function test_noise_and_smoothing(testCase)
% weak fluctuations in noisy images: noise adds to the TKE. Light smoothing reduces this error. The noise
% of u and v is not correlated, so the shear stress of a flow without fluctuations stays near zero.
[res, T] = shear_layer(testCase, 40, [256 512], 0.2, 0.005);
[raw, truth, inner] = statistics(res, T);
smoothed = statistics(pivlab.derive(res, "u", Smoothing="spatial", SmoothingStrength=0.3), T);
error_raw = mean(raw.tke(inner)) / mean(truth.tke(inner)) - 1;
error_smoothed = mean(smoothed.tke(inner)) / mean(truth.tke(inner)) - 1;
testCase.verifyGreaterThan(error_raw, 0.1, 'noise increases the TKE');
testCase.verifyLessThan(abs(error_smoothed), 0.5 * error_raw, 'light smoothing reduces the error');
[res, T] = shear_layer(testCase, 40, [256 512], 0, 0.005);
[floor_values, ~, inner] = statistics(res, T);
testCase.verifyLessThan(abs(mean(floor_values.reynolds_uv(inner))), 0.1 * mean(floor_values.tke(inner)), 'shear stress of pure noise');
end

function test_structures_of_the_window_size_are_lost(testCase)
% a limit of PIV, not of the statistics: structures as small as the window are averaged out
[res, T] = shear_layer(testCase, 20, [32 33], 1, 0);
[measured, truth, inner] = statistics(res, T);
testCase.verifyLessThan(mean(measured.tke(inner)), 0.2 * mean(truth.tke(inner)));
end

function test_stereo(testCase)
% fluctuations of all three components in mm (sheet: x right, y down, z away from camera 1)
n = 12;
p = 2 * pi * (0:n-1)' / n;
offsets = [0.10 * cos(p), 0.08 * cos(p + 1.1), 0.12 * cos(p + 2.4)];
c = helper_stereo_synthetic_case(fullfile(testCase.TestData.Dir, 'stereo'), n, 0, 'side', offsets);
S = pivlab.defaults();
S.analysis.InterrogationArea = 64;
S.analysis.Step = 32;
S.analysis.Passes = 3;
S.analysis.PassSizes = [32 32 32];
st = stereo.defaults();
st.disparity.InterrogationArea = 128;
st.disparity.PassSize2 = 64;
imgs = cell(1, 2);
for k = 1:2
    imgs{k} = pivlab.readImages(c.files{k}, "pairwise");
    imgs{k} = pivlab.preprocess(imgs{k}, Camera=c.lens{k}, CameraView="same", Verbose=false);
end
res = pivlab.stereo(imgs, c.boards, c.board, Settings=S, Stereo=st, Verbose=false);
res = pivlab.filter(res, Settings=S, Verbose=false);
t = pivlab.turbulence(pivlab.toMetric(res, DeltaT=0.001, Verbose=false));   % mm per ms = m/s
% truth in the axes of the result: board coordinates (the sheet is tilted by 1 deg), then y up and z toward
% the camera instead of y down and z away
in_board = offsets * c.sheet_pose.R' .* [1 -1 -1];
C = cov(in_board);
truth = struct('stdev_u', sqrt(C(1, 1)), 'stdev_v', sqrt(C(2, 2)), 'stdev_w', sqrt(C(3, 3)), 'tke', trace(C) / 2, ...
    'reynolds_uv', C(1, 2), 'reynolds_uw', C(1, 3), 'reynolds_vw', C(2, 3));
inner = false(size(t.u));
inner(4:end-3, 4:end-3) = true;
names = fieldnames(truth);
for k = 1:numel(names)
    [~, map] = pivlab.derive(t, names{k});
    measured = mean(map(inner), 'omitnan');
    testCase.verifyEqual(measured, truth.(names{k}), 'RelTol', 0.03, [names{k} ' (stereo-PIV)']);
end
end

%% ------------------------------------------------------------------ local functions

function [measured, truth, inner] = statistics(res, T)
% maps of all quantities of the result and of the true fields, in m/s
calibrated = pivlab.toMetric(res, DeltaT=0.001, PxPerMeter=10000, Verbose=false);
t = pivlab.turbulence(calibrated);
[u, v, ~, ~, C] = plot.temporal_stats(T.u, T.v, ones(size(T.u)), 'turbulence');
mean_velocity = struct('u', u, 'v', v, 'w', []);
quantities = plot.turbulence_quantities(false);
for k = 1:numel(quantities)
    name = quantities(k).name;
    [~, measured.(name)] = pivlab.derive(t, name);
    truth.(name) = plot.turbulence_map(C, mean_velocity, quantities(k).id, calibrated.calibration, []);
end
inner = false(size(u));
inner(3:end-2, 3:end-2) = true;
inner = inner & isfinite(measured.tke);
end

function [res, T] = shear_layer(testCase, n_pairs, wavelengths, strength, noise, robustness)
% PIV of synthetic image pairs of a shear layer, and the true displacements T.u, T.v at the vectors
% (px per frame, v downward). wavelengths: range of the size of the structures in px
if nargin < 6
    robustness = "standard";
end
sz = [448 448];
[X, Y] = meshgrid(1:4:sz(2) + 4, 1:4:sz(1) + 4);
rng(11);
files = strings(1, 2 * n_pairs);
F = cell(1, n_pairs);
for k = 1:n_pairs
    F{k} = random_waves(wavelengths);
    [u, v] = displacement(F{k}, X, Y, strength, sz);
    [A, B] = simulate.gui_images(X, Y, u, v, ImageSize=sz, Particles=45000, Diameter=3, DiameterVariation=0.5, ...
        Noise=noise, Seed=k);
    files(2 * k - 1) = fullfile(testCase.TestData.Dir, sprintf('shear_%03dA.tif', k));
    files(2 * k) = fullfile(testCase.TestData.Dir, sprintf('shear_%03dB.tif', k));
    imwrite(A, files(2 * k - 1));
    imwrite(B, files(2 * k));
end
res = pivlab.analyze(pivlab.readImages(files, "pairwise"), InterrogationArea=64, Step=32, Passes=3, ...
    PassSizes=[32 32], Robustness=robustness, Verbose=false);
res = pivlab.filter(res, Verbose=false);
x = double(res.px.x);
y = double(res.px.y);
T.u = zeros([size(x) n_pairs]);
T.v = T.u;
for k = 1:n_pairs
    % a vector is the displacement of the particles that are at x, y in image A
    [T.u(:, :, k), T.v(:, :, k)] = displacement(F{k}, x, y, strength, sz);
end
end

function W = random_waves(wavelengths)
% two independent random fields with variance 1: sums of 60 waves with random direction and phase
n = 60;
for i = 1:2
    lambda = wavelengths(1) + (wavelengths(2) - wavelengths(1)) * rand(n, 1);
    direction = 2 * pi * rand(n, 1);
    W(i).kx = 2 * pi ./ lambda .* cos(direction); %#ok<AGROW>
    W(i).ky = 2 * pi ./ lambda .* sin(direction); %#ok<AGROW>
    W(i).phase = 2 * pi * rand(n, 1); %#ok<AGROW>
    W(i).amplitude = randn(n, 1) * sqrt(2 / n); %#ok<AGROW>
end
end

function [u, v] = displacement(W, x, y, strength, sz)
% shear layer u = 4 tanh(r) with fluctuations: v' = 0.7 u' in size, correlation coefficient -0.5 (v downward)
field = cell(1, 2);
for i = 1:2
    field{i} = zeros(size(x));
    for m = 1:numel(W(i).kx)
        field{i} = field{i} + W(i).amplitude(m) * cos(W(i).kx(m) * x + W(i).ky(m) * y + W(i).phase(m));
    end
end
r = (y - sz(1) / 2) / 90;
sigma = strength * (0.35 + 0.65 * exp(-r.^2));
rho = -0.5;
u = 4 * tanh(r) + sigma .* field{1};
v = 0.5 + 0.7 * sigma .* (rho * field{1} + sqrt(1 - rho^2) * field{2});
end
