//! A 2D array. Values are stored column by column, as in MATLAB.
use std::io::Read;

#[derive(Clone, Default)]
pub struct Grid {
    pub h: usize,
    pub w: usize,
    pub d: Vec<f32>,
}

impl Grid {
    pub fn new(h: usize, w: usize) -> Self {
        Grid { h, w, d: vec![0.0; h * w] }
    }
    #[inline]
    pub fn at(&self, y: usize, x: usize) -> f32 {
        self.d[y + x * self.h]
    }
    pub fn col(&self, x: usize) -> &[f32] {
        &self.d[x * self.h..(x + 1) * self.h]
    }
}

/// Read a file of matlab_reference.m: one Grid per layer. 8 bit images: grey values 0..1
pub fn read_raw(path: &str) -> Vec<Grid> {
    let mut b = Vec::new();
    std::fs::File::open(path).unwrap_or_else(|e| panic!("{path}: {e}")).read_to_end(&mut b).unwrap();
    let n = |i: usize| i32::from_le_bytes(b[4 * i..4 * i + 4].try_into().unwrap()) as usize;
    let (h, w, layers) = (n(0), n(1), n(2));
    let body = &b[12..];
    let all: Vec<f32> = if body.len() == h * w * layers {
        body.iter().map(|&v| v as f32 / 255.0).collect()
    } else {
        body.chunks_exact(4).map(|c| f32::from_le_bytes(c.try_into().unwrap())).collect()
    };
    all.chunks_exact(h * w).map(|c| Grid { h, w, d: c.to_vec() }).collect()
}

/// Write a file in the same format (single)
pub fn write_raw(path: &str, layers: &[&Grid]) {
    let mut b: Vec<u8> = Vec::new();
    for n in [layers[0].h, layers[0].w, layers.len()] {
        b.extend((n as i32).to_le_bytes());
    }
    for v in layers.iter().flat_map(|g| &g.d) {
        b.extend(v.to_le_bytes());
    }
    std::fs::write(path, b).unwrap();
}
