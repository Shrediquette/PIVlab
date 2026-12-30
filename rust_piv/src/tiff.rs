//! Reads simple TIFF files, as most cameras write them: grey values with 8 or 16 bit, not compressed, first image of the file,
//! all lines one after the other. For everything else, the answer is None, and MATLAB reads the file.
use crate::prepare::Pixel;
use rayon::prelude::*;
use std::fs::File;
use std::io::{Read, Seek, SeekFrom};

pub struct Tiff {
    file: File,
    pub w: usize,
    /// lines of the whole image
    pub h: usize,
    /// 8 or 16
    pub bits: usize,
    /// position of the first pixel in the file
    start: usize,
}

fn read(file: &mut File, at: usize, n: usize) -> Option<Vec<u8>> {
    let mut b = Vec::new();
    b.try_reserve_exact(n).ok()?;
    file.seek(SeekFrom::Start(at as u64)).ok()?;
    file.take(n as u64).read_to_end(&mut b).ok()?;
    (b.len() == n).then_some(b)
}

pub fn open(name: &str) -> Option<Tiff> {
    let mut file = File::open(name).ok()?;
    let short = |b: &[u8]| u16::from_le_bytes([b[0], b[1]]) as usize;
    let long = |b: &[u8]| u32::from_le_bytes([b[0], b[1], b[2], b[3]]) as usize;
    let b = read(&mut file, 0, 8)?;
    if &b[..4] != b"II*\0" {
        return None;
    }
    let at = long(&b[4..]);
    let n = short(&read(&mut file, at, 2)?);
    let entries = read(&mut file, at + 2, 12 * n)?;
    // type, number of values, value (or its position in the file)
    let tag = |t: usize| entries.chunks_exact(12).find(|e| short(e) == t).map(|e| {
        (short(&e[2..]), long(&e[4..]), if short(&e[2..]) == 3 { short(&e[8..]) } else { long(&e[8..]) })
    });
    let one = |t: usize, default: Option<usize>| match tag(t) {
        Some((3 | 4, 1, value)) => Some(value),
        None => default,
        _ => None,
    };
    let (w, h, bits) = (one(256, None)?, one(257, None)?, one(258, None)?);
    let lines = one(278, Some(h))?.min(h); // per strip
    // not compressed, 0 = black, one value per pixel, not turned, first line at the top, whole numbers
    let simple = one(259, Some(1))? == 1 && one(262, None)? == 1 && one(277, Some(1))? == 1 && one(266, Some(1))? == 1
        && one(274, Some(1))? == 1 && one(339, Some(1))? == 1;
    if !simple || !(bits == 8 || bits == 16) || w == 0 || h == 0 || lines == 0 || w.max(h) > 1 << 20 {
        return None;
    }
    let (kind, strips, mut start) = tag(273)?;
    if !(kind == 4 || kind == 3 && strips == 1) || strips != h.div_ceil(lines) {
        return None;
    }
    if strips > 1 {
        let all: Vec<usize> = read(&mut file, start, 4 * strips)?.chunks_exact(4).map(long).collect();
        if all.windows(2).any(|p| p[1] != p[0] + lines * w * bits / 8) {
            return None;
        }
        start = all[0];
    }
    Some(Tiff { file, w, h, bits, start })
}

impl Tiff {
    /// Lines first .. first + h
    pub fn lines(&mut self, first: usize, h: usize) -> Option<Vec<u8>> {
        let line = self.w * self.bits / 8;
        read(&mut self.file, self.start + first * line, h * line)
    }
}

/// Line by line -> column by column. from: bytes of the file
pub fn turn<T: Pixel>(from: &[u8], to: &mut [T], h: usize, w: usize) {
    const B: usize = 32;
    to.par_chunks_mut(B * h).enumerate().for_each(|(k, to)| {
        for y0 in (0..h).step_by(B) {
            for (x, column) in to.chunks_exact_mut(h).enumerate() {
                for y in y0..(y0 + B).min(h) {
                    let i = y * w + B * k + x;
                    column[y] = if T::TOP == 255 { T::new(from[i] as i32) } else { T::new(u16::from_le_bytes([from[2 * i], from[2 * i + 1]]) as i32) };
                }
            }
        }
    });
}
