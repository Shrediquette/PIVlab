function tests = test_truth_turbulence
%TEST_TRUTH_TURBULENCE Turbulence statistics (pivlab.turbulence, plot.turbulence_*) against exact values.
%   The fluctuations are sines with a known amplitude and phase difference, sampled at N equally spaced
%   phases of one period, so that the variances and covariances are known in closed form:
%   mean of A cos(p) * B cos(p+phi) = A B cos(phi) / 2, times N/(N-1) (normalisation of std and var).
%   All axis settings and calibrations, 2D and stereo-PIV, signs, invalid vectors, phases, sessions,
%   and frames that are statistics themselves are never used. No PIVlab window.
%   Run with: run_pivlab_tests('test_truth_turbulence')
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
helper_setup_once(testCase);
F = helper_truth_flow('linear');
n = 12;
res = helper_truth_result(F, testCase.TestData.Dir, n, true);
x = double(res.px.x);
y = double(res.px.y);
T = helper_truth_field(F, x, y);
% amplitudes grow from left to right and from top to bottom, so every vector has its own value
[row, col] = ndgrid(1:size(x, 1), 1:size(x, 2));
D.A = 0.2 + 0.03 * col;
D.B = 0.3 + 0.02 * row;
D.C = 0.15 + 0.01 * (row + col);
D.phi = 1.1;     % phase of v (PIVlab, downward) relative to u
D.psi = 2.4;     % phase of w (away from the camera) relative to u
p = 2 * pi * reshape(0:n-1, 1, 1, n) / n;
u = T.u + D.A .* cos(p);
v = T.v + D.B .* cos(p + D.phi);
w = T.w + D.C .* cos(p + D.psi);
g = n / (n - 1);
D.uu = D.A.^2 / 2 * g;
D.vv = D.B.^2 / 2 * g;
D.ww = D.C.^2 / 2 * g;
D.uv = D.A .* D.B * cos(D.phi) / 2 * g;
D.uw = D.A .* D.C * cos(D.psi) / 2 * g;
D.vw = D.B .* D.C * cos(D.psi - D.phi) / 2 * g;
D.T = T;
D.F = F;
D.n = n;
D.Stereo = helper_truth_set(res, u, v, w);
D.Flat = helper_truth_set(res, u, v);
D.Dir = testCase.TestData.Dir;
D.Preferences = testCase.TestData.Preferences;
D.Root = testCase.TestData.Root;
testCase.TestData = D;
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

function test_all_quantities_stereo(testCase)
D = testCase.TestData;
C = helper_truth_cases();
for k = 1:numel(C)
    c = C(k);
    fv = c.calxy / c.t;
    t = pivlab.turbulence(helper_truth_calibrate(D.Stereo, c));
    % velocity along the axes of the user: u to the right (sx = 1), v upward (sy = 1), w along z = x cross y.
    % PIVlab's pixel data: v downward, w away from the camera
    su = c.sx;
    sv = -c.sy;
    sw = -c.sx * c.sy;
    check(testCase, t, "stdev_u", sqrt(D.uu) * fv, c);
    check(testCase, t, "stdev_v", sqrt(D.vv) * fv, c);
    check(testCase, t, "stdev_w", sqrt(D.ww) * fv, c);
    check(testCase, t, "tke", 0.5 * (D.uu + D.vv + D.ww) * fv^2, c);
    check(testCase, t, "reynolds_uv", su * sv * D.uv * fv^2, c);
    check(testCase, t, "reynolds_uw", su * sw * D.uw * fv^2, c);
    check(testCase, t, "reynolds_vw", sv * sw * D.vw * fv^2, c);
    E = helper_truth_expected(D.T, c, double(D.Stereo.px.x), double(D.Stereo.px.y), D.F.size);
    rms = sqrt((D.uu + D.vv + D.ww) / 3) * fv;
    check(testCase, t, "turbulence_intensity", 100 * rms ./ sqrt(E.u.^2 + E.v.^2 + E.w.^2), c);
    % the vectors of the frame are the mean velocity
    helper_truth_verify(testCase, t.u, E.u, 1e-9, [c.name ': mean u']);
    helper_truth_verify(testCase, t.v, E.v, 1e-9, [c.name ': mean v']);
    helper_truth_verify(testCase, t.w, E.w, 1e-9, [c.name ': mean w']);
    testCase.verifyEqual(t.units, c.units, [c.name ': units of the vectors']);
    testCase.verifyEqual(t.frameLabels, "TURBULENCE of frames 1:" + D.n);
end
end

function test_all_quantities_2d(testCase)
D = testCase.TestData;
C = helper_truth_cases();
for k = 1:numel(C)
    c = C(k);
    fv = c.calxy / c.t;
    t = pivlab.turbulence(helper_truth_calibrate(D.Flat, c));
    check(testCase, t, "stdev_u", sqrt(D.uu) * fv, c);
    check(testCase, t, "stdev_v", sqrt(D.vv) * fv, c);
    check(testCase, t, "tke", 0.5 * (D.uu + D.vv) * fv^2, c);
    check(testCase, t, "reynolds_uv", -c.sx * c.sy * D.uv * fv^2, c);
    [~, ti] = pivlab.derive(t, "turbulence_intensity", ReferenceVelocity=3 * fv);
    helper_truth_verify(testCase, ti, 100 * sqrt((D.uu + D.vv) / 2) / 3, 1e-9, [c.name ': turbulence intensity, given reference']);
    testCase.verifyEqual(helper_error_id('pivlab.derive', t, "stdev_w"), 'pivlab:derive:notAvailable', '2D result has no w');
end
end

function test_calibration_before_or_after(testCase)
% the covariances are kept in pixel units: calibrating afterwards gives the same
D = testCase.TestData;
C = helper_truth_cases('short');
t0 = pivlab.turbulence(D.Stereo);
quantities = plot.turbulence_quantities(true);
for k = 1:numel(C)
    before = pivlab.turbulence(helper_truth_calibrate(D.Stereo, C(k)));
    after = helper_truth_calibrate(t0, C(k));
    for i = 1:numel(quantities)
        [~, a] = pivlab.derive(before, quantities(i).name);
        [~, b] = pivlab.derive(after, quantities(i).name);
        testCase.verifyEqual(a, b, [C(k).name ': ' quantities(i).name]);
    end
end
end

function test_statistics_frames_are_never_used(testCase)
% a result with real frames and frames that are already means (as a session of the PIVlab window)
D = testCase.TestData;
clean = pivlab.turbulence(D.Stereo);
r = D.Stereo;
% two more frames with the mean velocity, marked as statistics
m = pivlab.temporal(D.Stereo, "mean");
w = cat(3, r.px.w, m.px.w, m.px.w);
r = helper_truth_set(r, cat(3, r.px.u, m.px.u, m.px.u), cat(3, r.px.v, m.px.v, m.px.v), w);
r.isMean(D.n + 1:D.n + 2) = true;
quantities = plot.turbulence_quantities(true);
% default selection: only the real frames
t = pivlab.turbulence(r);
testCase.verifyEqual(t.frameLabels, "TURBULENCE of frames 1:" + D.n, 'frames of the default selection');
for k = 1:numel(quantities)
    [~, a] = pivlab.derive(clean, quantities(k).name);
    [~, b] = pivlab.derive(t, quantities(k).name);
    testCase.verifyEqual(b, a, [quantities(k).name ': mean frames were used']);
end
% they would change the result: the test above can fail
cheat = r;
cheat.isMean(:) = false;
[~, a] = pivlab.derive(clean, "tke");
[~, b] = pivlab.derive(pivlab.turbulence(cheat), "tke");
testCase.verifyLessThan(max(b(:) ./ a(:)), 0.95);
% asked for explicitly: refused, for all statistics
for selection = {1:D.n + 1, [1 2 D.n + 2], D.n + 1:D.n + 2, {1:4, D.n:D.n + 1}}
    testCase.verifyEqual(helper_error_id('pivlab.turbulence', r, 'Frames', selection{1}), 'pivlab:temporal:frames');
    testCase.verifyEqual(helper_error_id('pivlab.temporal', r, "mean", 'Frames', selection{1}), 'pivlab:temporal:frames');
end
testCase.verifyEqual(helper_error_id('pivlab.turbulence', t), 'pivlab:temporal:frames', 'statistics of statistics');
end

function test_same_as_std_and_schwarz(testCase)
% random data with missing vectors: standard deviation as MATLAB's std, abs(u'v') <= std(u) std(v)
D = testCase.TestData;
rng(3);
sz = size(D.Stereo.px.u);
u = randn(sz);
v = 0.6 * u + randn(sz);
w = -0.3 * u + randn(sz);
u(4, 5, 2:6) = NaN;
v(4, 5, 2:6) = NaN;
w(4, 5, 2:6) = NaN;
v(7, 7, 1) = NaN;       % one component missing: the frame does not count for any product
t = pivlab.turbulence(helper_truth_set(D.Stereo, u, v, w));
[~, su] = pivlab.derive(t, "stdev_u");
[~, sv] = pivlab.derive(t, "stdev_v");
[~, uv] = pivlab.derive(t, "reynolds_uv");
u(isnan(v)) = NaN;
helper_truth_verify(testCase, su, std(u, 0, 3, 'omitnan'), 1e-12, 'std u');
helper_truth_verify(testCase, sv, std(v, 0, 3, 'omitnan'), 1e-12, 'std v');
testCase.verifyLessThanOrEqual(max(abs(uv) ./ (su .* sv), [], 'all'), 1 + 1e-12, 'Schwarz inequality');
c = cov(squeeze(u(10, 10, :)), -squeeze(v(10, 10, :)));   % default axes: v upward
testCase.verifyEqual(uv(10, 10), c(1, 2), 'RelTol', 1e-12, 'covariance as MATLAB''s cov');
[~, ~, ~, ~, C] = plot.temporal_stats(u, v, ones(sz), 'turbulence');   % called without w
testCase.verifyEqual([C.uu(10, 10) C.uv(10, 10)], [su(10, 10)^2 -uv(10, 10)], 'RelTol', 1e-9);
testCase.verifyFalse(isfield(C, 'ww'));
end

function test_invalid_vectors(testCase)
% less than 25 % valid measurements: NaN; interpolated vectors are included otherwise
D = testCase.TestData;
r = D.Stereo;
tv = ones(size(r.typevector));
tv(5, 7, 1:9) = 2;     % 3 of 12 valid -> not enough
tv(9, 3, 1:7) = 2;     % 5 of 12 valid -> kept, all 12 frames are used
tv(2, 2, :) = 0;       % masked in all frames
r.typevector = tv;
t = pivlab.turbulence(r);
quantities = plot.turbulence_quantities(true);
for k = 1:numel(quantities)
    [~, map] = pivlab.derive(t, quantities(k).name);
    testCase.verifyTrue(isnan(map(5, 7)), [quantities(k).name ': less than 25 % valid']);
    testCase.verifyFalse(isnan(map(9, 3)), [quantities(k).name ': enough valid vectors']);
end
[~, map] = pivlab.derive(t, "stdev_u");
testCase.verifyEqual(map(9, 3), sqrt(D.uu(9, 3)), 'RelTol', 1e-9, 'interpolated vectors are included');
testCase.verifyEqual([t.typevector(5, 7) t.typevector(9, 3) t.typevector(2, 2)], [2 2 0]);
end

function test_smoothed_velocities_are_used(testCase)
% data smoothing applied before (pivlab.derive with Smoothing): the statistics use the smoothed field
D = testCase.TestData;
rng(5);
noise = 0.3 * randn(size(D.Flat.px.u));
r = helper_truth_set(D.Flat, D.Flat.px.u + noise, D.Flat.px.v + noise);
s = pivlab.derive(r, "u", Smoothing="spatial", SmoothingStrength=1);
t = pivlab.turbulence(s);
[~, su] = pivlab.derive(t, "stdev_u");
helper_truth_verify(testCase, su, std(s.px.u_smoothed, 0, 3), 1e-9, 'std of the smoothed field');
[~, raw] = pivlab.derive(pivlab.turbulence(r), "stdev_u");
testCase.verifyLessThan(mean(su(:)), mean(raw(:)), 'smoothing removes noise');
end

function test_phases(testCase)
% one frame per phase; a phase has the fluctuations of its own frames
D = testCase.TestData;
sel = {1:3:D.n, 2:3:D.n};
t = pivlab.turbulence(D.Flat, Frames=sel);
testCase.verifyEqual(size(t.u, 3), 2);
testCase.verifyEqual(t.frameLabels, ["TURBULENCE of frames 1:3:10 #1"; "TURBULENCE of frames 2:3:11 #2"]);
[~, uv] = pivlab.derive(t, "reynolds_uv");
for k = 1:2
    c = cov(squeeze(D.Flat.px.u(6, 8, sel{k})), -squeeze(D.Flat.px.v(6, 8, sel{k})));
    testCase.verifyEqual(uv(6, 8, k), c(1, 2), 'RelTol', 1e-9, sprintf('phase %d', k));
end
end

function test_turbulence_intensity_reference(testCase)
D = testCase.TestData;
C.uu = [4 4 4]; C.vv = [0 0 0]; C.uv = [0 0 0];
v = struct('u', [3 0 -2], 'v', [4 0 0], 'w', []);
cal = struct('calu', 0.5, 'calv', -0.5);
rms = sqrt(4 / 2) * 0.5;
testCase.verifyEqual(plot.turbulence_map(C, v, 16, cal, []), 100 * rms ./ [2.5 NaN 1], 'RelTol', 1e-12, 'local mean, 0 -> NaN');
testCase.verifyEqual(plot.turbulence_map(C, v, 16, cal, NaN), 100 * rms ./ [2.5 NaN 1], 'RelTol', 1e-12);
testCase.verifyEqual(plot.turbulence_map(C, v, 16, cal, 0), 100 * rms ./ [2.5 NaN 1], 'RelTol', 1e-12);
testCase.verifyEqual(plot.turbulence_map(C, v, 16, cal, 8), 100 * rms ./ [8 8 8], 'RelTol', 1e-12);
testCase.verifyEqual(plot.turbulence_map(C, v, 16, cal, -8), 100 * rms ./ [8 8 8], 'RelTol', 1e-12, 'never negative');
testCase.verifyEqual(D.n, 12);
end

function test_errors_and_help(testCase)
D = testCase.TestData;
testCase.verifyEqual(helper_error_id('pivlab.turbulence', D.Flat, 'Frames', 3), 'pivlab:turbulence:frames', 'one frame');
testCase.verifyEqual(helper_error_id('pivlab.turbulence', D.Flat, 'Frames', [3 3]), 'pivlab:turbulence:frames', 'the same frame twice');
testCase.verifyEqual(helper_error_id('pivlab.turbulence', D.Flat, 'Frames', [1 99]), 'pivlab:temporal:frames');
testCase.verifyEqual(helper_error_id('pivlab.derive', D.Flat, "tke"), 'pivlab:derive:notAvailable', 'not a turbulence result');
testCase.verifyEqual(helper_error_id('pivlab.derive', pivlab.temporal(D.Flat, "mean"), "tke"), 'pivlab:derive:notAvailable');
testCase.verifyEqual(helper_error_id('pivlab.temporal', D.Flat, "std"), 'pivlab:temporal:operation');
testCase.verifyEqual(helper_error_id('pivlab.temporal', D.Flat, "tke"), 'pivlab:temporal:operation');
end

function test_session_round_trip_and_display(testCase)
D = testCase.TestData;
C = helper_truth_cases('short');
t = pivlab.turbulence(helper_truth_calibrate(D.Flat, C(8)), Frames={1:6, 7:12});
file = fullfile(D.Dir, 'turbulence_session.mat');
pivlab.saveSession(t, file, Verbose=false);
s = pivlab.loadSession(file);
testCase.verifyEqual(s.isMean, [true; true]);
quantities = plot.turbulence_quantities(false);
for k = 1:numel(quantities)
    [~, a] = pivlab.derive(t, quantities(k).name);
    [~, b] = pivlab.derive(s, quantities(k).name);
    testCase.verifyEqual(b, a, 'RelTol', 1e-12, quantities(k).name);
end
% colour map with its unit
fig = pivlab.display(t, Overlay="reynolds_uv", Frame=2);
bar = findobj(fig, 'Type', 'ColorBar');
testCase.verifyEqual(char(bar.Label.String), 'Reynolds shear stress u''v'' in (m/s)^2');
close(fig);
% a vector without a value (here less than 25 % valid) has no colour, everything else has one
r = D.Flat;
r.typevector(10, 10, 1:10) = 2;
t = pivlab.turbulence(r);
fig = pivlab.display(t, Overlay="reynolds_uv", Vectors=false);
map = findobj(fig, 'Type', 'image');
alpha = map(1).AlphaData;
px = [round(t.px.y(10, 10)) round(t.px.x(10, 10))];
testCase.verifyEqual(alpha(px(1), px(2)), 0, 'missing value is transparent');
testCase.verifyGreaterThan(alpha(px(1) + 40, px(2) + 40), 0.5);
testCase.verifyGreaterThan(alpha(3, 3), 0.5, 'border: mean of the valid values');
close(fig);
end

%% ------------------------------------------------------------------ local functions

function check(testCase, t, quantity, expected, c)
[~, map] = pivlab.derive(t, quantity);
helper_truth_verify(testCase, map, expected, 1e-9, sprintf('%s: %s', c.name, quantity));
end
