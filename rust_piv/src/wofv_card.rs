//! Optical flow on the graphics card: Level::minimize (wofv.rs) for all patches of an image at the same time.
//! The card calculates the function, its gradient and all scalar products, the processor decides about the next step.
use crate::gpu::{bytes, Card, Use};
use crate::wavelet::Tables;
use crate::wofv::{cubic_minimum, Level, EVALUATIONS, ITERATIONS, STEPS, TOLERANCE};
use std::collections::HashMap;

const VECTORS: usize = 22;
const DOTS: usize = 39;
/// Number of values for one workgroup in "dots" and "combine"
const PART: usize = 4096;

/// Shaders, and the tables of wavelet.rs
#[derive(Default)]
pub struct Shaders {
    pipelines: HashMap<(usize, &'static str), wgpu::ComputePipeline>,
    tables: HashMap<usize, [wgpu::Buffer; 2]>,
}

/// Search of one patch, see +wOFV/minimize.m
#[derive(Default)]
struct Search {
    f: f64,
    slope: f64,
    t: f64,
    evaluations: usize,
    iterations: usize,
    gamma: f64,
    /// places of the stored steps, oldest first
    places: Vec<usize>,
    /// scalar products: step * change, change * scaling * change
    sy: Vec<Vec<f64>>,
    yz: Vec<Vec<f64>>,
}

enum Next {
    /// the result is the old or the new vector of coefficients
    Finished { new: bool },
    Command([[u32; 4]; 6]),
}

impl Search {
    /// f, dots: results of the last calculation
    fn next(&mut self, patch: usize, f: f64, dots: &[f64]) -> Next {
        self.evaluations += 1;
        let [largest, longest, dg, dy, yhy, ghg, yhg] = dots[..7].try_into().unwrap();
        let floats = |v: [f64; 4]| v.map(|v| (v as f32).to_bits());
        if self.evaluations == 1 {
            self.f = f;
            if largest <= TOLERANCE {
                return Next::Finished { new: false };
            }
            (self.gamma, self.slope) = (1.0, -ghg);
            if self.slope > -TOLERANCE {
                return Next::Finished { new: false };
            }
            (self.t, self.iterations) = (1.0, 1);
            return Next::Command([[patch as u32, 1, 8, 0], floats([0.0, 1.0, 1.0, 0.0]), [0; 4], [0; 4], [0; 4], [0; 4]]);
        }
        let t = self.t;
        if !(f <= self.f + 1e-4 * t * self.slope) {
            // shorter steps until the value is small enough
            let shorter = if f.is_finite() { cubic_minimum(t, self.f, self.slope, f, dg) } else { 0.5 * t };
            self.t = shorter.max(1e-3 * t).min(0.6 * t);
            if self.t * longest <= TOLERANCE {
                return Next::Finished { new: false }; // no better value in this direction
            }
            return Next::Command([[patch as u32, 0, 8, self.places.len() as u32], floats([t, self.t, 0.0, 0.0]), [0; 4], [0; 4], [0; 4], [0; 4]]);
        }
        let change = (f - self.f).abs();
        self.f = f;
        if largest <= TOLERANCE || t * longest <= TOLERANCE || change < TOLERANCE || self.evaluations >= EVALUATIONS || self.iterations >= ITERATIONS {
            return Next::Finished { new: true };
        }
        self.iterations += 1;
        // the last step belongs to the stored steps
        let mut place = 8;
        if t * dy > 1e-10 {
            place = self.places.len();
            if place == STEPS {
                place = self.places.remove(0);
                for all in [&mut self.sy, &mut self.yz] {
                    all.remove(0);
                    all.iter_mut().for_each(|row| { row.remove(0); });
                }
            }
            for (k, &p) in self.places.iter().enumerate() {
                self.sy[k].push(dots[23 + p]);
                self.yz[k].push(dots[31 + p]);
            }
            self.places.push(place);
            self.sy.push(vec![0.0; self.places.len()]); // only the upper triangle is used
            self.yz.push((0..self.places.len() - 1).map(|k| *self.yz[k].last().unwrap()).chain([yhy]).collect());
            *self.sy.last_mut().unwrap().last_mut().unwrap() = t * dy;
            self.gamma = t * dy / yhy;
        }
        // direction from all stored steps at once (Byrd, Nocedal, Schnabel 1994)
        let n = self.places.len();
        let a: Vec<f64> = self.places.iter().map(|&p| if p == place { t * dg } else { dots[7 + p] }).collect();
        let b: Vec<f64> = self.places.iter().map(|&p| if p == place { yhg } else { dots[15 + p] }).collect();
        let (mut c, mut p) = (vec![0.0; n], vec![0.0; n]);
        for i in (0..n).rev() {
            c[i] = (a[i] - (i + 1..n).map(|k| self.sy[i][k] * c[k]).sum::<f64>()) / self.sy[i][i];
        }
        for i in 0..n {
            let right = self.sy[i][i] * c[i] + self.gamma * ((0..n).map(|k| self.yz[i][k] * c[k]).sum::<f64>() - b[i]);
            p[i] = (right - (0..i).map(|k| self.sy[k][i] * p[k]).sum::<f64>()) / self.sy[i][i];
        }
        self.slope = -(self.gamma * ghg + (0..n).map(|k| p[k] * a[k] - self.gamma * c[k] * b[k]).sum::<f64>());
        if !(self.slope <= -TOLERANCE) {
            return Next::Finished { new: true };
        }
        self.t = 1.0;
        let mut factors = [0.0; 2 * STEPS];
        for (k, &place) in self.places.iter().enumerate() {
            factors[place] = p[k];
            factors[STEPS + place] = self.gamma * c[k];
        }
        let four = |k: usize| floats(factors[4 * k..4 * k + 4].try_into().unwrap());
        Next::Command([[patch as u32, 1, place as u32, n as u32], floats([t, 1.0, self.gamma, 0.0]), four(0), four(1), four(2), four(3)])
    }
}

struct Pass {
    pipeline: wgpu::ComputePipeline,
    group: wgpu::BindGroup,
    /// number of workgroups for one patch, and in which direction the patches follow each other
    count: [usize; 3],
    along: usize,
}

impl Card {
    /// How many patches can be calculated at the same time?
    pub fn flow_patches(&self, n: usize) -> Result<usize, String> {
        let limits = self.device.limits();
        let largest = (VECTORS * n * n / 2 * 4) as u64; // the largest buffer
        let free = (self.info.free as f64).min(0.8 * self.info.memory as f64) * 0.8;
        let possible = (limits.max_storage_buffer_binding_size.min(limits.max_buffer_size) / largest).min((free / Self::flow_memory(n) as f64) as u64);
        if possible == 0 || 8 * n + 1024 > limits.max_compute_workgroup_storage_size as usize {
            return Err("the patches are too large for this graphics card".into());
        }
        Ok((possible as usize).min((1_000_000_000 / Self::flow_memory(n)).max(1))) // more are not faster
    }

    /// Graphics memory for one patch [bytes]
    pub fn flow_memory(n: usize) -> usize {
        110 * (n + 3) * (n + 3)
    }

    fn flow_pipeline(&mut self, size: usize, name: &'static str) -> wgpu::ComputePipeline {
        let device = &self.device;
        self.flow.pipelines.entry((size, name)).or_insert_with(|| {
            let code = if size > 0 { format!("const SIZE: u32 = {size}u;\n{}", include_str!("wofv_lines.wgsl")) } else { include_str!("wofv.wgsl").to_string() };
            let module = device.create_shader_module(wgpu::ShaderModuleDescriptor { label: None, source: wgpu::ShaderSource::Wgsl(code.into()) });
            device.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
                label: Some(name), layout: None, module: &module, entry_point: Some(name), cache: None,
                compilation_options: wgpu::PipelineCompilationOptions { zero_initialize_workgroup_memory: false, ..Default::default() },
            })
        }).clone()
    }

    /// Copy the images of a pyramid level to the graphics card. size: size of the patches at the finest pyramid level
    pub fn flow_level(&mut self, levels: &[Level], size: usize) -> Result<(), String> {
        let n = levels[0].n;
        let mut images: Vec<&[u8]> = Vec::new();
        levels.iter().for_each(|l| images.extend([bytes(&l.c0), bytes(&l.c1)]));
        self.flow_upload("flow images", &images, levels.len() * 2 * (size + 3) * (size + 3))?;
        let masks: Vec<&[u8]> = levels.iter().map(|l| bytes(l.mask)).collect();
        self.flow_upload("flow mask", &masks, levels.len() * size * size)?;
        if !self.flow.tables.contains_key(&n) {
            let (rows, values) = Tables::get(n).for_card();
            let tables = [self.constant(bytes(&rows), Use::STORAGE), self.constant(bytes(&values), Use::STORAGE)];
            self.flow.tables.insert(n, tables);
        }
        Ok(())
    }

    /// Copy the parts one after the other into a buffer with at least this number of values
    fn flow_upload(&mut self, name: &'static str, parts: &[&[u8]], values: usize) -> Result<(), String> {
        let (upload, _) = self.upload(parts)?;
        let to = self.buffer(name, values * 4, Use::STORAGE | Use::COPY_DST | Use::COPY_SRC);
        let mut encoder = self.device.create_command_encoder(&Default::default());
        encoder.copy_buffer_to_buffer(&upload, 0, &to, 0, parts.iter().map(|p| p.len() as u64).sum::<u64>());
        self.queue.submit([encoder.finish()]);
        Ok(())
    }

    /// Submit the work and get the first values of a buffer
    fn flow_read(&mut self, mut encoder: wgpu::CommandEncoder, from: &wgpu::Buffer, values: usize) -> Result<Vec<f32>, String> {
        let read = self.buffer("flow read", values * 4, Use::MAP_READ | Use::COPY_DST);
        encoder.copy_buffer_to_buffer(from, 0, &read, 0, values as u64 * 4);
        self.queue.submit([encoder.finish()]);
        let slice = read.slice(..values as u64 * 4);
        slice.map_async(wgpu::MapMode::Read, |_| ());
        self.device.poll(wgpu::PollType::wait_indefinitely()).map_err(|e| e.to_string())?;
        let result = bytemuck::cast_slice(&slice.get_mapped_range().map_err(|e| e.to_string())?).to_vec();
        read.unmap();
        Ok(result)
    }

    /// Level::minimize for all patches. size: size of the patches at the finest pyramid level. x: start values and result
    pub fn flow_minimize(&mut self, levels: &[Level], size: usize, m: usize, scaling: &[Vec<f32>], x: &mut [Vec<f32>]) -> Result<(), String> {
        let (n, count) = (levels[0].n, levels.len());
        let (mm, nn, length) = (m * m, n * n, 2 * m * m);
        let own = VECTORS * length;
        // sums per patch: image term, smoothness term, scalar products
        let groups = length.div_ceil(PART);
        let results = nn / 256 + 2 * m + groups * DOTS;
        let storage = Use::STORAGE | Use::COPY_DST | Use::COPY_SRC;
        let most = size * size;
        let vectors = self.buffer("flow vectors", count * VECTORS * most / 2 * 4, storage);
        let part = self.buffer("flow part", count * 2 * most * 4, storage);
        let coarse = self.buffer("flow coarse", count * most / 2 * 4, storage);
        let v = self.buffer("flow field", count * 2 * most * 4, storage);
        let moved = self.buffer("flow moved", count * 2 * most * 4, storage);
        let derived = self.buffer("flow derived", count * (12 * mm).max(10) * 4, storage);
        let result = self.buffer("flow result", count * results * 4, storage);
        let commands = self.buffer("flow commands", count * 96, storage);
        let (images, valid) = (self.buffers["flow images"].clone(), self.buffers["flow mask"].clone());
        let [rows, values] = self.flow.tables[&n].clone();

        // start values
        let data: Vec<&[u8]> = x.iter().zip(scaling).flat_map(|(x, h)| [bytes(x), bytes(h)]).collect();
        let (upload, starts) = self.upload(&data)?;
        let mut encoder = self.device.create_command_encoder(&Default::default());
        let bytes_of = |values: usize| values as u64 * 4;
        for p in 0..count {
            for (from, to) in [(0, 0), (0, 2), (1, 5)] {
                encoder.copy_buffer_to_buffer(&upload, starts[2 * p + from] as u64, &vectors, bytes_of(p * own + to * length), bytes_of(length));
            }
        }

        // all steps of one calculation
        let mut passes: Vec<Pass> = Vec::new();
        {
            let mut add = |card: &mut Card, size: usize, name: &'static str, settings: &[u32], buffers: &[(u32, &wgpu::Buffer)], count: [usize; 3], along: usize| {
                let pipeline = card.flow_pipeline(size, name);
                let settings = card.constant(bytes(settings), Use::UNIFORM);
                let entries: Vec<wgpu::BindGroupEntry> = [(0, &settings)].iter().chain(buffers)
                    .map(|&(binding, b)| wgpu::BindGroupEntry { binding, resource: b.as_entire_binding() }).collect();
                let group = card.device.create_bind_group(&wgpu::BindGroupDescriptor { label: None, layout: &pipeline.get_bind_group_layout(0), entries: &entries });
                passes.push(Pass { pipeline, group, count, along });
            };
            let general = |first: usize| [n as u32, length as u32, levels[0].eta.to_bits(), first as u32, results as u32, 0, 0, 0];
            add(self, 0, "combine", &general(0), &[(1, &commands), (7, &vectors)], [groups, 1, 1], 1);
            #[derive(Default)]
            struct Lines { k_in: usize, k_out: usize, from: usize, r: usize, add: usize, src: [usize; 4], dst: [usize; 4], step: usize }
            let mut lines = |card: &mut Card, name: &'static str, count: usize, l: Lines, from: &wgpu::Buffer, to: &wgpu::Buffer| {
                let factor = if l.k_out == n && l.src[3] == m && count == n && name == "up" { 0.5f32 } else { 1.0 };
                let mut s = [m, l.k_in, l.k_out, l.from, l.r, l.add, 0, nn / 256].map(|v| v as u32).to_vec();
                s[6] = factor.to_bits();
                s.extend(l.src.iter().chain(&l.dst).chain(&[l.step, 2 * length, results, 0]).map(|&v| v as u32));
                let mut buffers = vec![(1, &commands), (3, to), (4, &rows), (5, &values), (2, from)];
                if name == "down" { buffers.push((6, &result)) }
                add(card, size, name, &s, &buffers, [count, 2, 1], 1);
            };
            // displacement of all pixels
            lines(self, "up", m, Lines { k_in: m, k_out: m, from: 1, src: [2 * length, own, mm, m], dst: [0, 2 * mm, mm, 1], step: m, ..Default::default() }, &vectors, &part);
            lines(self, "up", m, Lines { k_in: m, k_out: m, from: 1, src: [0, 2 * mm, mm, m], dst: [0, 2 * mm, mm, 1], step: m, ..Default::default() }, &part, &coarse);
            lines(self, "up", m, Lines { k_in: m, k_out: n, src: [0, 2 * mm, mm, m], dst: [0, 2 * m * n, m * n, 1], step: m, ..Default::default() }, &coarse, &part);
            lines(self, "up", n, Lines { k_in: m, k_out: n, src: [0, 2 * m * n, m * n, m], dst: [0, 2 * nn, nn, 1], step: n, ..Default::default() }, &part, &v);
            // image term and its gradient
            let image = Lines { k_in: n, k_out: m, from: 1, src: [0, 2 * nn, 0, n], dst: [0, 2 * m * n, m * n, 1], step: n, ..Default::default() };
            let gradient = [3 * length, own, mm];
            let second = Lines { k_in: n, k_out: m, src: [0, 2 * m * n, m * n, n], dst: [gradient[0], own, mm, 1], step: m, ..Default::default() };
            // smoothness term
            let all = 12 * mm;
            let derive = Lines { k_in: m, k_out: 5 * m, src: [0, 2 * mm, mm, m], dst: [0, all, 5 * mm, 1], step: m, ..Default::default() };
            let smooth = Lines { k_in: m, k_out: m, from: 2, r: 2, src: [0, all, 0, m], dst: [0, 2 * mm, mm, 1], step: m, ..Default::default() };
            let last = Lines { k_in: m, k_out: m, r: 2, add: 1, src: [0, 2 * mm, mm, m], dst: [gradient[0], own, mm, m], step: 1, ..Default::default() };
            let mut later = Vec::new();
            later.push(("down", n, image, &moved, &part));
            later.push(("down", m, second, &part, &vectors));
            later.push(("derive", m, derive, &coarse, &derived));
            later.push(("down", m, smooth, &derived, &part));
            later.push(("down", m, last, &part, &vectors));
            for (name, count, l, from, to) in later {
                lines(self, name, count, l, from, to);
            }
            add(self, 0, "image", &general(0), &[(1, &commands), (2, &images), (3, &valid), (4, &v), (5, &moved), (6, &result)], [n / 16, n / 16, 1], 2);
            add(self, 0, "dots", &general(nn / 256 + 2 * m), &[(1, &commands), (6, &result), (7, &vectors)], [groups, 1, 1], 1);
        }
        passes[5..11].rotate_right(1); // the image term comes before its gradient

        // search
        let mut search: Vec<Search> = (0..count).map(|_| Search::default()).collect();
        let mut active: Vec<(usize, [[u32; 4]; 6])> = (0..count).map(|p| (p, [[p as u32, 0, 8, 0], [0; 4], [0; 4], [0; 4], [0; 4], [0; 4]])).collect();
        let mut place = vec![0; count];
        let mut first = true;
        while !active.is_empty() {
            let all: Vec<[[u32; 4]; 6]> = active.iter().map(|a| a.1).collect();
            self.queue.write_buffer(&commands, 0, bytes(&all));
            {
                let mut c = encoder.begin_compute_pass(&Default::default());
                for pass in &passes[first as usize..] {
                    let mut count = pass.count;
                    count[pass.along] *= active.len();
                    let [x, y, z] = count;
                    c.set_pipeline(&pass.pipeline);
                    c.set_bind_group(0, &pass.group, &[]);
                    c.dispatch_workgroups(x as u32, y as u32, z as u32);
                }
            }
            first = false;
            let sums = self.flow_read(encoder, &result, active.len() * results)?;
            encoder = self.device.create_command_encoder(&Default::default());
            let mut next = Vec::new();
            for ((p, _), sums) in active.iter().zip(sums.chunks_exact(results)) {
                let (value, rest) = sums.split_at(nn / 256 + 2 * m);
                let f = value.iter().map(|&v| v as f64).sum::<f64>();
                let mut dots = [0.0f64; DOTS];
                for part in rest.chunks_exact(DOTS) {
                    for (k, (sum, &v)) in dots.iter_mut().zip(part).enumerate() {
                        *sum = if k < 2 { sum.max(v as f64) } else { *sum + v as f64 };
                    }
                }
                match search[*p].next(*p, f, &dots) {
                    Next::Finished { new } => place[*p] = 2 * new as usize,
                    Next::Command(c) => next.push((*p, c)),
                }
            }
            active = next;
        }
        // result
        let out = self.buffer("flow out", count * most / 2 * 4, storage);
        for (p, place) in place.iter().enumerate() {
            encoder.copy_buffer_to_buffer(&vectors, bytes_of(p * own + place * length), &out, bytes_of(p * length), bytes_of(length));
        }
        let all = self.flow_read(encoder, &out, count * length)?;
        x.iter_mut().zip(all.chunks_exact(length)).for_each(|(x, all)| x.copy_from_slice(all));
        Ok(())
    }
}
