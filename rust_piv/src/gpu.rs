//! The passes on the graphics card. The validation and smoothing between the passes stays on the processor.
use crate::grid::Grid;
use crate::piv::{Layout, Vector};
use std::collections::HashMap;
use wgpu::util::DeviceExt;
use wgpu::BufferUsages as Use;

pub struct Gpu {
    device: wgpu::Device,
    queue: wgpu::Queue,
    pub name: String,
    enlarge: wgpu::ComputePipeline,
    deform: wgpu::ComputePipeline,
    correlate: HashMap<usize, (wgpu::ComputePipeline, wgpu::Buffer)>,
    buffers: HashMap<&'static str, wgpu::Buffer>,
}

fn bytes<T: bytemuck::Pod>(v: &[T]) -> &[u8] {
    bytemuck::cast_slice(v)
}

impl Gpu {
    pub fn new() -> Option<Gpu> {
        let mut d = wgpu::InstanceDescriptor::new_without_display_handle();
        d.backends = wgpu::Backends::VULKAN;
        let instance = wgpu::Instance::new(d);
        let adapter = pollster::block_on(instance.request_adapter(&wgpu::RequestAdapterOptions {
            power_preference: wgpu::PowerPreference::HighPerformance,
            ..Default::default()
        })).ok()?;
        let (device, queue) = pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor {
            required_limits: adapter.limits(),
            ..Default::default()
        })).ok()?;
        let module = device.create_shader_module(wgpu::ShaderModuleDescriptor { label: None, source: wgpu::ShaderSource::Wgsl(include_str!("deform.wgsl").into()) });
        let enlarge = pipeline(&device, &module, "enlarge");
        let deform = pipeline(&device, &module, "deform");
        Some(Gpu { name: adapter.get_info().name, device, queue, enlarge, deform, correlate: HashMap::new(), buffers: HashMap::new() })
    }

    /// buffer with at least this size (reused in the next analysis)
    fn buffer(&mut self, name: &'static str, size: usize, usage: Use) -> wgpu::Buffer {
        let size = size as u64;
        if self.buffers.get(name).is_none_or(|b| b.size() < size) {
            let b = self.device.create_buffer(&wgpu::BufferDescriptor { label: Some(name), size, usage, mapped_at_creation: false });
            self.buffers.insert(name, b);
        }
        self.buffers[name].clone()
    }

    pub fn load(&mut self, a: &Grid, b: &Grid) {
        for (name, g) in [("a", a), ("b", b)] {
            let buffer = self.buffer(name, g.d.len() * 4, Use::STORAGE | Use::COPY_DST);
            self.queue.write_buffer(&buffer, 0, bytes(&g.d));
        }
        self.queue.submit([]); // start the upload
    }

    fn bind(&self, p: &wgpu::ComputePipeline, buffers: &[&wgpu::Buffer]) -> wgpu::BindGroup {
        let entries: Vec<wgpu::BindGroupEntry> = buffers.iter().enumerate()
            .map(|(i, b)| wgpu::BindGroupEntry { binding: i as u32, resource: b.as_entire_binding() }).collect();
        self.device.create_bind_group(&wgpu::BindGroupDescriptor { label: None, layout: &p.get_bind_group_layout(0), entries: &entries })
    }

    fn uniform(&self, data: &[u8]) -> wgpu::Buffer {
        self.device.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: None, contents: data, usage: Use::UNIFORM })
    }

    /// One pass; shift: displacement for the deformation (not in the first pass). size: image with margin
    pub fn pass(&mut self, l: &Layout, size: (usize, usize), shift: Option<(&Grid, &Grid)>, spline: bool, weight: Option<&[f32]>, last: bool) -> Vec<Vector> {
        let (ih, iw) = size;
        let n = l.ny * l.nx;
        let mut encoder = self.device.create_command_encoder(&Default::default());
        let run = |encoder: &mut wgpu::CommandEncoder, p: &wgpu::ComputePipeline, g: &wgpu::BindGroup, x: usize, y: usize| {
            let mut c = encoder.begin_compute_pass(&Default::default());
            c.set_pipeline(p);
            c.set_bind_group(0, g, &[]);
            c.dispatch_workgroups(x as u32, y as u32, 1);
        };
        let image_b = self.buffers["b"].clone();
        let (mut second, mut by, mut bx, mut bh) = (image_b.clone(), l.y0, l.x0, ih);
        if let Some((u, v)) = shift {
            let uv: Vec<[f32; 2]> = u.d.iter().zip(&v.d).map(|(&u, &v)| [u, v]).collect();
            let uv_buffer = self.device.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: None, contents: bytes(&uv), usage: Use::STORAGE });
            let (h, w) = ((l.ny + 1) * l.step, (l.nx + 1) * l.step);
            let mut data: Vec<u8> = Vec::new();
            let head = [l.step, l.ny, l.nx, l.y0, l.x0, ih, iw, spline as usize, h, w, 0, 0].map(|v| v as u32);
            data.extend(bytes(&head));
            data.extend(bytes(&crate::piv::lanczos()));
            let p = self.uniform(&data);
            let mut source = image_b;
            if spline {
                let (h2, w2) = (2 * (ih + 20), 2 * (iw + 20));
                let big = self.buffer("big", h2 * w2 * 4, Use::STORAGE);
                // the shader file has one binding list; enlarge does not use uv
                let entries = [(0, &p), (1, &source), (3, &big)].map(|(i, b)| wgpu::BindGroupEntry { binding: i, resource: b.as_entire_binding() });
                let g = self.device.create_bind_group(&wgpu::BindGroupDescriptor { label: None, layout: &self.enlarge.get_bind_group_layout(0), entries: &entries });
                run(&mut encoder, &self.enlarge, &g, h2.div_ceil(8), w2.div_ceil(8));
                source = big;
            }
            second = self.buffer("deformed", h * w * 4, Use::STORAGE);
            let g = self.bind(&self.deform, &[&p, &source, &uv_buffer, &second]);
            run(&mut encoder, &self.deform, &g, h.div_ceil(8), w.div_ceil(8));
            (by, bx, bh) = (0, 0, h);
        }
        let ia = l.ia;
        if !self.correlate.contains_key(&ia) {
            let head = format!("const N: u32 = {ia}u; const LOG: u32 = {}u; const NN: u32 = {}u;\n", ia.trailing_zeros(), ia * ia);
            let code = head + include_str!("correlate.wgsl");
            let module = self.device.create_shader_module(wgpu::ShaderModuleDescriptor { label: None, source: wgpu::ShaderSource::Wgsl(code.into()) });
            let tw: Vec<[f32; 2]> = (0..ia / 2).map(|k| {
                let f = -2.0 * std::f64::consts::PI * k as f64 / ia as f64;
                [f.cos() as f32, f.sin() as f32]
            }).collect();
            let tw = self.device.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: None, contents: bytes(&tw), usage: Use::STORAGE });
            self.correlate.insert(ia, (pipeline(&self.device, &module, "main"), tw));
        }
        let p = self.uniform(bytes(&[l.step, l.ny, l.nx, l.y0, l.x0, ih, by, bx, bh, shift.is_none() as usize, last as usize, weight.is_some() as usize].map(|v| v as u32)));
        let none = [0.0f32];
        let weight = self.device.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: None, contents: bytes(weight.unwrap_or(&none)), usage: Use::STORAGE });
        let out = self.buffer("out", n * 20, Use::STORAGE | Use::COPY_SRC);
        let read = self.buffer("read", n * 20, Use::MAP_READ | Use::COPY_DST);
        let (pipe, tw) = &self.correlate[&ia];
        let g = self.bind(pipe, &[&p, &self.buffers["a"], &second, &weight, tw, &out]);
        run(&mut encoder, pipe, &g, n.min(1024), n.div_ceil(1024));
        encoder.copy_buffer_to_buffer(&out, 0, &read, 0, (n * 20) as u64);
        self.queue.submit([encoder.finish()]);
        let slice = read.slice(..(n * 20) as u64);
        slice.map_async(wgpu::MapMode::Read, |r| r.unwrap());
        self.device.poll(wgpu::PollType::wait_indefinitely()).unwrap();
        let limit = ia as f32 / 2.0;
        let found = {
            let view = slice.get_mapped_range().unwrap();
            let all: &[Vector] = bytemuck::cast_slice(&view);
            all.iter().map(|v| {
                let mut v = *v;
                for d in &mut v[..4] {
                    if !(*d <= limit) { *d = f32::NAN } // no result, or displacement too large
                }
                v
            }).collect()
        };
        read.unmap();
        found
    }
}

fn pipeline(device: &wgpu::Device, module: &wgpu::ShaderModule, entry: &str) -> wgpu::ComputePipeline {
    device.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
        label: Some(entry), layout: None, module, entry_point: Some(entry), compilation_options: Default::default(), cache: None,
    })
}
