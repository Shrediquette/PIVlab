// Ensemble correlation (ensemble.rs), after fast_windows.wgsl: the correlation matrix of a window is added to the sum of all image pairs.
// weight: one value per window, 0 = masked in this image pair. result: sum of offset, of the correlation coefficient, number of pairs
@group(0) @binding(9) var<storage, read_write> total: array<f32>;

fn peaks(window: u32, li: u32) {
    if (!structured || weight[window] == 0.0) { return; }
    if (li == 0u) { result[window] += vec4(0.0, coefficient, 1.0, 0.0); }
    if (!ok) { return; }
    for (var i = li; i < WW; i += 256u) { total[window * WW + i] += plane(i) * size; }
    if (li == 0u) { result[window] += vec4(offset * size, 0.0, 0.0, 0.0); }
}
