%% Tests of wOFV.analyze (optical flow): MATLAB and Rust version, processor and graphics card, no GUI
%
% Run with:
%   runtests('unittests/test_core_optical_flow.m')

function tests = test_core_optical_flow
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
addpath(helper_root());
% particles in a smooth flow, displacement up to 2 px, no symmetry between x and y
h = 200;
w = 280;
rng(7);
n = 4000;
px = -10 + (w + 20)*rand(n,1); % position in the middle between both images
py = -10 + (h + 20)*rand(n,1);
[pu, pv] = flow(px, py);
testCase.TestData.A = particle_image(px - pu/2, py - pv/2, h, w);
testCase.TestData.B = particle_image(px + pu/2, py + pv/2, h, w);
testCase.TestData.s = struct('smoothness',40, 'levels',3, 'median',0, 'patch_size',[], 'parallel',0, 'use_gpu',0, 'use_rust',0, 'show_progress',0);
end

function [u, v] = flow(x, y)
u = 1.5 + 0.5*sin(2*pi*y/150);
v = -0.7 + 0.4*cos(2*pi*x/170);
end

function I = particle_image(px, py, h, w)
I = zeros(h, w);
for k = 1:numel(px)
    x = max(1, round(px(k))-4):min(w, round(px(k))+4);
    y = max(1, round(py(k))-4):min(h, round(py(k))+4);
    I(y,x) = I(y,x) + 0.8*exp(-((y' - py(k)).^2 + (x - px(k)).^2)/1.2);
end
I = uint8(255*min(I, 1));
end

function check_truth(testCase, x, y, u, v, valid, name)
[u0, v0] = flow(x, y);
e = hypot(u - u0, v - v0);
testCase.verifyLessThan(sqrt(mean(e(valid).^2)), 0.12, [name ': error of the displacement']);
testCase.verifyLessThan(abs(mean(u(valid) - u0(valid))), 0.02, [name ': offset in x']);
testCase.verifyLessThan(abs(mean(v(valid) - v0(valid))), 0.02, [name ': offset in y']);
end

%% Filter matrices
function test_filter_matrices(testCase)
for n = [16 64 256]
    F = wOFV.filter_matrices(n);
    testCase.verifyEqual(double(F.Fw*F.FwInv), eye(n/2), 'AbsTol', 1e-5, 'wavelet transform and back');
end
end

%% Known displacement, all versions
function test_all_versions(testCase)
D = testCase.TestData;
[x, y, u, v, typevector] = wOFV.analyze(D.A, D.B, [], [], D.s);
testCase.verifySize(u, [199 279]);
testCase.verifyEqual([x(1) y(1) x(end) y(end)], [1 1 279 199]);
testCase.verifyTrue(all(typevector(:) == 1));
check_truth(testCase, x, y, u, v, true(size(u)), 'MATLAB');
versions = [1 0; 0 1; 1 1]; % Rust, graphics card
possible = [piv_rust.available, piv.gpu_available, piv_rust.available && piv_rust.gpu_available];
for k = 1:3
    if possible(k)
        s = D.s;
        s.use_rust = versions(k,1);
        s.use_gpu = versions(k,2);
        [~, ~, u2, v2] = wOFV.analyze(D.A, D.B, [], [], s);
        d = hypot(u2 - u, v2 - v);
        testCase.verifyLessThan(median(d(:)), 0.01, sprintf('Rust %d, graphics card %d: other result', versions(k,:)));
        check_truth(testCase, x, y, u2, v2, true(size(u)), sprintf('Rust %d, graphics card %d', versions(k,:)));
    end
end
end

%% Mask, ROI, median filter, patches of a chosen size
function test_mask_roi_median(testCase)
D = testCase.TestData;
masked = false(200, 280);
masked(60:110, 90:160) = true;
D.A(masked) = 0;
D.B(masked) = 0;
D.s.median = 3;
D.s.patch_size = 64;
for rust = 0:double(piv_rust.available)
    D.s.use_rust = rust;
    [x, y, u, v, typevector] = wOFV.analyze(D.A, D.B, masked, [21 11 200 150], D.s);
    testCase.verifySize(u, [150 200]);
    testCase.verifyEqual([x(1) y(1) x(end) y(end)], [21 11 220 160]);
    inside = masked(11:160, 21:220);
    testCase.verifyEqual(logical(typevector), ~inside);
    testCase.verifyTrue(all(u(inside) == 0) && all(v(inside) == 0), 'vectors in the mask');
    testCase.verifyFalse(any(isnan(u(:)) | isnan(v(:))));
    far = conv2(double(inside), ones(9), 'same') == 0;
    check_truth(testCase, x, y, u, v, far, sprintf('mask, Rust %d', rust));
end
end

function test_everything_masked(testCase)
D = testCase.TestData;
D.s.use_rust = 1;
[~, ~, u, v, typevector] = wOFV.analyze(D.A, D.B, true(200, 280), [], D.s);
testCase.verifyTrue(all(u(:) == 0) && all(v(:) == 0) && all(typevector(:) == 0));
end

function test_empty_images(testCase)
% no particles: no displacement, no error
Z = zeros(100, 100, 'uint8');
s = testCase.TestData.s;
for rust = 0:double(piv_rust.available)
    s.use_rust = rust;
    [~, ~, u, v] = wOFV.analyze(Z, Z, [], [], s);
    testCase.verifyLessThan(max(abs([u(:); v(:)])), 1e-3);
end
end

function test_area_too_small(testCase)
D = testCase.TestData;
testCase.verifyError(@() wOFV.analyze(D.A, D.B, [], [1 1 50 100], D.s), 'PIVlab:areaTooSmall');
end

%% Wrong inputs must not end MATLAB
function test_rust_wrong_inputs(testCase)
testCase.assumeTrue(piv_rust.available, 'Rust does not run on this computer');
A = zeros(100, 100, 'single');
ok = {A, A, A, [1; 1], [64 0.1 3 0], 2, 0};
wrong = {1, zeros(100); 2, A(1:50,:); 4, [40; 1]; 4, [1; 1.5]; 4, zeros(2,0); 5, [60 0.1 3 0]; 5, [64 0.1 4 0]; 5, [64 NaN 3 0]; 5, [64 0.1 3 4]; 5, 64};
for k = 1:size(wrong, 1)
    inputs = ok;
    inputs{wrong{k,1}} = wrong{k,2};
    testCase.verifyError(@() piv_rust.rust_mex('optical flow', inputs{:}), 'PIVlab:rust_mex');
end
end
