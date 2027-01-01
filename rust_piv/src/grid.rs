//! A 2D array. Values are stored column by column, as in MATLAB.
use rayon::prelude::*;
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
    pub fn picture(&self) -> Picture<'_> {
        Picture { h: self.h, w: self.w, values: Values::Single(&self.d) }
    }
}

/// An image as MATLAB stores it: h x w values
#[derive(Clone, Copy)]
pub struct Picture<'a> {
    pub h: usize,
    pub w: usize,
    pub values: Values<'a>,
}

#[derive(Clone, Copy)]
pub enum Values<'a> {
    U8(&'a [u8]),
    U16(&'a [u16]),
    Single(&'a [f32]),
    Double(&'a [f64]),
}

impl Picture<'_> {
    /// 8 or 16 bit
    pub fn small(&self) -> bool {
        matches!(self.values, Values::U8(_) | Values::U16(_))
    }

    /// Lowest grey value
    pub fn low(&self) -> f32 {
        match self.values {
            Values::U8(d) => d.par_chunks(1 << 16).map(|c| c.iter().copied().min().unwrap()).min().unwrap() as f32 / 255.0,
            Values::U16(d) => d.par_chunks(1 << 16).map(|c| c.iter().copied().min().unwrap()).min().unwrap() as f32 / 65535.0,
            Values::Single(d) => crate::piv::range(d).0,
            Values::Double(_) => crate::piv::range(&self.grid().d).0,
        }
    }

    /// Column x, 8 and 16 bit: grey values 0..1
    pub fn column(&self, x: usize, to: &mut [f32]) {
        let part = x * self.h..(x + 1) * self.h;
        match self.values {
            Values::U8(d) => to.iter_mut().zip(&d[part]).for_each(|(t, &v)| *t = v as f32 / 255.0),
            Values::U16(d) => to.iter_mut().zip(&d[part]).for_each(|(t, &v)| *t = v as f32 / 65535.0),
            Values::Single(d) => to.copy_from_slice(&d[part]),
            Values::Double(d) => to.iter_mut().zip(&d[part]).for_each(|(t, &v)| *t = v as f32),
        }
    }

    pub fn grid(&self) -> Grid {
        let mut g = Grid::new(self.h, self.w);
        g.d.par_chunks_mut(self.h).enumerate().with_min_len(32).for_each(|(x, c)| self.column(x, c));
        g
    }

    pub fn with_margin(&self, pad: usize, margin: f32) -> Grid {
        let mut g = Grid::default();
        self.with_margin_to(pad, margin, &mut g);
        g
    }

    pub fn with_margin_to(&self, pad: usize, margin: f32, g: &mut Grid) {
        let (h, w) = (self.h + 2 * pad, self.w + 2 * pad);
        if (g.h, g.w) != (h, w) {
            *g = Grid::new(h, w);
        }
        g.d.par_chunks_mut(h).enumerate().with_min_len(32).for_each(|(x, c)| self.column_with_margin(x, pad, margin, c));
    }

    /// Column x of the image with a margin
    pub fn column_with_margin(&self, x: usize, pad: usize, margin: f32, to: &mut [f32]) {
        if x < pad || x >= pad + self.w {
            return to.fill(margin);
        }
        to[..pad].fill(margin);
        self.column(x - pad, &mut to[pad..pad + self.h]);
        to[pad + self.h..].fill(margin);
    }

    /// Lowest grey value, standard deviation
    pub fn statistics(&self) -> (f32, f32) {
        let empty = || (f32::INFINITY, 0.0f64, 0.0f64);
        let (low, sum, squares) = (0..self.w).into_par_iter().with_min_len(32).fold(|| (vec![0.0f32; self.h], empty()), |(mut c, s), x| {
            self.column(x, &mut c);
            let (mut low, mut sum, mut squares) = ([f32::INFINITY; 16], [0.0f32; 16], [0.0f32; 16]);
            for (i, &v) in c.iter().enumerate() {
                let i = i % 16;
                low[i] = if v < low[i] { v } else { low[i] };
                sum[i] += v;
                squares[i] += v * v;
            }
            let add = |a: [f32; 16]| a.iter().map(|&v| v as f64).sum::<f64>();
            (c, (low.iter().copied().fold(s.0, f32::min), s.1 + add(sum), s.2 + add(squares)))
        }).map(|(_, s)| s).reduce(empty, |a, b| (a.0.min(b.0), a.1 + b.1, a.2 + b.2));
        let n = (self.h * self.w) as f64;
        (low, (squares / n - (sum / n).powi(2)).max(0.0).sqrt() as f32)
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
