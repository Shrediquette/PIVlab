// First and second peak of a window of the least squares matching (lsm.rs), after fast_windows.wgsl
const NONE: f32 = 1e30; // = no result, NaN in gpu.rs
struct Fit { x: f32, y: f32, width: f32 }

// 3-point Gauss fit; f: values at the centre, above, below, left, right
fn fit(i: u32, f: array<f32, 5>) -> Fit {
    var r = Fit(NONE, NONE, 0.0);
    let largest = f32(W * W) / 36.0;
    r.width = largest;
    if (!(f[0] > 0.0)) { return r; }
    let l0 = log(f[0]);
    let vertical = f[1] > 0.0 && f[2] > 0.0;
    let horizontal = f[3] > 0.0 && f[4] > 0.0;
    var cy = 0.0;
    if (vertical) {
        cy = 2.0 * log(f[1]) - 4.0 * l0 + 2.0 * log(f[2]);
        if (cy < 0.0 && -2.0 / cy < largest) { r.width = -2.0 / cy; }
    }
    if (vertical && horizontal) {
        let left = log(f[3]); let right = log(f[4]);
        let cx = 2.0 * left - 4.0 * l0 + 2.0 * right;
        if (cx != 0.0 && cy != 0.0) {
            let centre = f32(W / 2u);
            let d = vec2(f32(i / W) - centre + (left - right) / cx, f32(i % W) - centre + (log(f[1]) - log(f[2])) / cy);
            if (all(abs(d) < vec2(centre - 1.0))) { r.x = d.x; r.y = d.y; }
        }
    }
    return r;
}
fn neighbours(i: u32) -> array<u32, 5> { // the correlation matrix is periodic
    let y = i % W; let x = i / W;
    return array<u32, 5>(i, (y + W - 1u) % W + x * W, (y + 1u) % W + x * W, y + (x + W - 1u) % W * W, y + (x + 1u) % W * W);
}

// Search the first and the second peak
fn peaks(window: u32, li: u32) {
    // first peak
    var range = vec4<f32>(-1e30, 0.0, 1e30, 0.0);
    for (var i = li; i < WW; i += 256u) {
        let v = plane(i);
        range = better(range, vec4(v, f32(i), v, 0.0));
    }
    range = all_peak(range, li);
    let lowest = range.z;
    let base = select(0.0, lowest, p.first == 1u); // the mean of the correlation matrix is 0
    var best = range;
    if (p.weighted == 1u) {
        best = vec4<f32>(-1e30, 0.0, 1e30, 0.0);
        for (var i = li; i < WW; i += 256u) {
            let v = base + (plane(i) - base) * weight[i];
            best = better(best, vec4(v, f32(i), v, 0.0));
        }
        best = all_peak(best, li);
    }
    let i1 = u32(best.y);
    var f: array<f32, 5>;
    var n = neighbours(i1);
    for (var k = 0u; k < 5u; k++) {
        var v = plane(n[k]);
        if (p.weighted == 1u) { v = base + (v - base) * weight[n[k]]; }
        f[k] = v - best.z;
    }
    let one = fit(i1, f);

    // second peak: remove the first one, search again
    var two = Fit(NONE, NONE, 0.0);
    if (p.last == 1u) {
        let limited = p.first == 1u && p.weighted == 1u;
        var second = vec4<f32>(0.0, 0.0, 0.0, 0.0);
        for (var i = li; i < WW; i += 256u) {
            let y = i % W; let x = i / W;
            if (y == 0u || x == 0u || y == W - 1u || x == W - 1u) { continue; }
            let d = vec2(f32(x) - f32(i1 / W), f32(y) - f32(i1 % W));
            var v = (plane(i) - lowest) * (1.0 - exp(-dot(d, d) / (2.0 * one.width)));
            if (limited) { v *= weight[i]; }
            second = better(second, vec4(v, f32(i), 0.0, 0.0));
        }
        second = all_peak(second, li);
        if (second.x > 0.0) {
            let i2 = u32(second.y);
            n = neighbours(i2);
            for (var k = 0u; k < 5u; k++) {
                f[k] = plane(n[k]) - lowest;
                if (limited) { f[k] *= weight[n[k]]; }
            }
            two = fit(i2, f);
        }
    }
    if (li == 0u && window < p.ny * p.nx) {
        result[window] = select(vec4(NONE), vec4(one.x, one.y, two.x, two.y), ok);
    }
}
