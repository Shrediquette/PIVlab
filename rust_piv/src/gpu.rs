//! The parts of the least squares matching (lsm.rs), the FFT algorithm (piv.rs) and the ensemble correlation (ensemble.rs) that run on the graphics card. The
//! calculations with the vector grid (validation, smoothing, choice of the window size) stay on the processor.
use crate::fast_fft;
use crate::grid::{Grid, Picture, Values};
use crate::lsm::{Axis, DenseField, Weights};
use crate::piv::{range, Layout, Vector};
use rayon::prelude::*;
use std::collections::HashMap;
use wgpu::util::DeviceExt;
pub(crate) use wgpu::BufferUsages as Use;

/// Size of the intermediate sums, larger images are calculated in several parts
const PART: usize = 256 << 20;
const COMBOS: usize = 18; // see lsm_match.wgsl
/// Memory for the correlation of large windows, more windows are calculated in several parts
const WINDOWS: usize = 64 << 20;

/// Larger images can be calculated in several parts (pixel columns), this is the size of a part in pixels. The result is the same, but with
/// less memory, more MATLAB workers can use the graphics card at the same time. One pair at a time is slower in parts.
/// See also gpu_memory.m
pub const IMAGE_PART: usize = 2_500_000;

/// What the choice between several graphics cards needs to know
pub struct Info {
    pub name: String,
    /// a graphics chip without own memory, e.g. inside of the processor
    pub integrated: bool,
    /// own memory [bytes]
    pub memory: u64,
    /// the part of it that no program is using now [bytes]
    pub free: u64,
}

/// Shaders for the correlation with one window size, and the factors for the FFT
enum Correlation {
    /// together: windows per workgroup, one workgroup does everything in its fast memory
    Small { main: wgpu::ComputePipeline, factors: wgpu::Buffer, together: usize },
    /// see fast_large.wgsl. lines: columns, rows, columns back. per_group: lines per workgroup. each: columns back that are needed
    Large { start: wgpu::ComputePipeline, lines: [wgpu::ComputePipeline; 3], keep: Option<wgpu::ComputePipeline>, finish: wgpu::ComputePipeline,
        factors: wgpu::Buffer, per_group: usize, each: usize },
}

/// One pass of the FFT algorithm or of the ensemble correlation
pub struct Job<'a> {
    pub l: &'a Layout,
    /// displacement for the deformation (not in the first pass)
    pub field: Option<(&'a Grid, &'a Grid)>,
    pub spline: bool,
    /// weights for the correlation matrix. Ensemble: 1 value per window, 0 = masked
    pub weight: Option<&'a [f32]>,
    pub last: bool,
    pub linear: bool,
    pub gauss_2d: bool,
    /// y, x
    pub shifts: &'a [(isize, isize)],
    /// ensemble correlation: Ensemble::reference
    pub ensemble: Option<f32>,
}

/// Settings of the least squares matching
pub struct Matching<'a> {
    /// window for the correction of uneven light
    pub light: usize,
    /// there are areas with only one grey value
    pub constant: bool,
    pub masked: Option<&'a [bool]>,
    /// for every window size: bin, weights in y and in x direction
    pub windows: &'a [(usize, Vec<Weights>, Vec<Weights>)],
    /// positions of the vectors
    pub yr: Axis,
    pub xr: Axis,
}

/// The two images with margin
pub enum Images<'a> {
    /// 8 or 16 bit images without margin. pad: width of the margin, low: its value
    Small { images: [&'a Picture<'a>; 2], pad: usize, low: f32 },
    Grids([&'a Grid; 2]),
}

impl<'a> Images<'a> {
    /// grids: the images with margin, only needed if they are not 8 or 16 bit images
    pub fn new(images: [&'a Picture<'a>; 2], pad: usize, low: f32, grids: [&'a Grid; 2]) -> Self {
        if images[0].small() && images[1].small() { Images::Small { images, pad, low } } else { Images::Grids(grids) }
    }

    fn size(&self) -> (usize, usize) {
        match self {
            Images::Small { images, pad, .. } => (images[0].h + 2 * pad, images[0].w + 2 * pad),
            Images::Grids(grids) => (grids[0].h, grids[0].w),
        }
    }
}

/// Part of a large image that is on the graphics card
pub struct Part {
    /// first column of vectors
    column: usize,
    /// first pixel column and number of pixel columns of image 1 and 2
    a: (usize, usize),
    b: (usize, usize),
}

impl Part {
    /// first, end: pixel columns of image 1. moved: smallest and largest displacement of image 2. w: pixel columns of the whole image
    fn new(column: usize, first: isize, end: isize, moved: Option<(f32, f32)>, w: usize) -> Part {
        let inside = |first: isize, end: isize| {
            let (first, end) = (first.clamp(0, w as isize - 1) as usize, end.clamp(1, w as isize) as usize);
            (first, end.max(first + 1) - first)
        };
        let a = inside(first, end);
        let b = moved.map_or(a, |(lo, hi)| inside(first + lo.floor() as isize - 10, end + hi.ceil() as isize + 10)); // 10 more for the interpolation
        Part { column, a, b }
    }
}

/// Smallest and largest displacement in the pixel columns first..end
fn displacement_limits(field: &DenseField, first: usize, end: usize) -> (f32, f32) {
    let h = field.u.h;
    let (one, last) = (field.column_node(first).0, (field.column_node(end - 1).0 + 4).min(field.u.w));
    let (lo, hi) = range(&field.u.d[one * h..last * h]);
    let more = 0.3 * (hi - lo); // the cubic interpolation can be larger than the vectors
    (lo - more, hi + more)
}

pub struct Card {
    pub(crate) device: wgpu::Device,
    pub(crate) queue: wgpu::Queue,
    pub info: Info,
    pipelines: HashMap<&'static str, wgpu::ComputePipeline>,
    /// Key: algorithm and constants
    correlate: HashMap<String, Correlation>,
    pub(crate) buffers: HashMap<&'static str, wgpu::Buffer>,
    /// optical flow, see wofv_card.rs
    pub(crate) flow: crate::wofv_card::Shaders,
    h: usize,
    w: usize,
}

pub(crate) fn bytes<T: bytemuck::Pod>(v: &[T]) -> &[u8] {
    bytemuck::cast_slice(v)
}

fn uints(v: &[usize]) -> Vec<u8> {
    let mut v: Vec<u32> = v.iter().map(|&v| v as u32).collect();
    v.resize(v.len().next_multiple_of(4), 0);
    bytes(&v).to_vec()
}

/// Graphics memory of the least squares matching for one image pair [bytes].
/// All buffers with the size of the images: 76 bytes per pixel, the sums, and the correlation of large windows
pub fn memory_needed(h: usize, w: usize) -> usize {
    76 * (h + 20) * (w + 20) + PART + WINDOWS
}

/// The same for the FFT algorithm: 4 images, the enlarged image, and the deformed image (repeated correlation: 5 of them)
pub fn memory_needed_fft(h: usize, w: usize, repeat: bool) -> usize {
    (if repeat { 52 } else { 36 }) * (h + 20) * (w + 20) + WINDOWS / 2 * 3 + (48 << 20)
}

/// Graphics memory that all programs together use now [bytes], from the performance counters of Windows. (The answer of Vulkan
/// does not contain the memory of other programs.) If the memory is full, Windows moves it to the normal memory: very slow
#[cfg(windows)]
fn memory_in_use(luid: [u8; 8]) -> Option<u64> {
    use std::ffi::c_void;
    #[link(name = "pdh", kind = "raw-dylib")]
    extern "system" {
        fn PdhOpenQueryW(source: *const u16, user: usize, query: *mut *mut c_void) -> u32;
        fn PdhAddEnglishCounterW(query: *mut c_void, path: *const u16, user: usize, counter: *mut *mut c_void) -> u32;
        fn PdhCollectQueryData(query: *mut c_void) -> u32;
        fn PdhGetFormattedCounterValue(counter: *mut c_void, format: u32, kind: *mut u32, value: *mut [u64; 2]) -> u32;
        fn PdhCloseQuery(query: *mut c_void) -> u32;
    }
    const LARGE: u32 = 0x400;
    let low = u32::from_le_bytes(luid[..4].try_into().unwrap());
    let high = u32::from_le_bytes(luid[4..].try_into().unwrap());
    let path: Vec<u16> = format!("\\GPU Adapter Memory(luid_0x{high:08x}_0x{low:08x}_phys_0)\\Dedicated Usage\0").encode_utf16().collect();
    let (mut query, mut counter) = (std::ptr::null_mut(), std::ptr::null_mut());
    let mut value = [0u64; 2]; // status, number
    unsafe {
        if PdhOpenQueryW(std::ptr::null(), 0, &mut query) != 0 {
            return None;
        }
        let ok = PdhAddEnglishCounterW(query, path.as_ptr(), 0, &mut counter) == 0
            && PdhCollectQueryData(query) == 0
            && PdhGetFormattedCounterValue(counter, LARGE, std::ptr::null_mut(), &mut value) == 0;
        PdhCloseQuery(query);
        ok.then_some(value[1])
    }
}
#[cfg(not(windows))]
fn memory_in_use(_: [u8; 8]) -> Option<u64> {
    None
}

/// The best graphics card: one with own memory, and of several the one with the largest memory. index: use this one instead (tests)
fn choose(index: Option<usize>) -> Option<(wgpu::Adapter, Info)> {
    let mut d = wgpu::InstanceDescriptor::new_without_display_handle();
    d.backends = wgpu::Backends::VULKAN;
    let instance = wgpu::Instance::new(d);
    let mut all: Vec<(wgpu::Adapter, Info)> = pollster::block_on(instance.enumerate_adapters(wgpu::Backends::VULKAN)).into_iter().filter_map(|a| {
        let info = a.get_info();
        if info.device_type == wgpu::DeviceType::Cpu {
            return None; // a graphics card that is only simulated
        }
        let (memory, id) = unsafe {
            a.as_hal::<wgpu::hal::api::Vulkan>().map_or((0, [0; 8]), |v| {
                let vulkan = v.shared_instance().raw_instance();
                let m = vulkan.get_physical_device_memory_properties(v.raw_physical_device());
                let memory = m.memory_heaps[..m.memory_heap_count as usize].iter().filter(|h| h.flags.as_raw() & 1 == 1).map(|h| h.size).max().unwrap_or(0);
                let mut id = ash::vk::PhysicalDeviceIDProperties::default();
                vulkan.get_physical_device_properties2(v.raw_physical_device(), &mut ash::vk::PhysicalDeviceProperties2::default().push_next(&mut id));
                (memory, id.device_luid)
            })
        };
        let used = memory_in_use(id).unwrap_or(memory / 5);
        Some((a, Info { name: info.name, integrated: info.device_type != wgpu::DeviceType::DiscreteGpu, memory, free: memory.saturating_sub(used) }))
    }).collect();
    if let Some(i) = index {
        return (i < all.len()).then(|| all.swap_remove(i));
    }
    all.into_iter().max_by_key(|(_, i)| (!i.integrated, i.memory))
}

impl Card {
    /// The graphics card that new() uses
    pub fn find() -> Option<Info> {
        choose(None).map(|c| c.1)
    }

    pub fn new(index: Option<usize>) -> Result<Card, String> {
        let none = |_| "no suitable graphics card was found".to_string();
        let (adapter, info) = choose(index).ok_or_else(|| none(String::new()))?;
        let (device, queue) = pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor {
            required_limits: adapter.limits(),
            // memory is taken in blocks of this size (standard: 256 MB, too much for several workers)
            memory_hints: wgpu::MemoryHints::Manual { suballocated_device_memory_block_size: 16 << 20..32 << 20 },
            ..Default::default()
        })).map_err(|e| none(e.to_string()))?;
        Ok(Card { info, device, queue, pipelines: HashMap::new(), correlate: HashMap::new(), buffers: HashMap::new(), flow: Default::default(), h: 0, w: 0 })
    }

    /// Shader that does not depend on the window size. All shaders of a file are translated when the first one is needed
    fn shader(&mut self, name: &str) -> wgpu::ComputePipeline {
        if !self.pipelines.contains_key(name) {
            let (code, names) = [
                (include_str!("deform.wgsl"), &["enlarge", "displace"][..]),
                (include_str!("unpack.wgsl"), &["unpack"]),
                (include_str!("lsm_image.wgsl"), &["deform", "light_sums", "light", "gradients"]),
                (include_str!("lsm_match.wgsl"), &["vertical", "solve"]),
            ].into_iter().find(|f| f.1.contains(&name)).unwrap();
            let module = self.device.create_shader_module(wgpu::ShaderModuleDescriptor { label: None, source: wgpu::ShaderSource::Wgsl(code.into()) });
            self.pipelines.extend(names.iter().map(|&name| (name, pipeline(&self.device, &module, name))));
        }
        self.pipelines[name].clone()
    }

    /// buffer with at least this size (reused in the next analysis)
    pub(crate) fn buffer(&mut self, name: &'static str, size: usize, usage: Use) -> wgpu::Buffer {
        let size = size as u64;
        if self.buffers.get(name).is_none_or(|b| b.size() < size) {
            self.buffers.remove(name);
            let b = self.device.create_buffer(&wgpu::BufferDescriptor { label: Some(name), size, usage, mapped_at_creation: false });
            self.buffers.insert(name, b);
        }
        self.buffers[name].clone()
    }

    pub(crate) fn constant(&self, data: &[u8], usage: Use) -> wgpu::Buffer {
        self.device.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: None, contents: data, usage })
    }

    /// The buffers of a shader and their numbers
    pub(crate) fn group(&self, p: &wgpu::ComputePipeline, buffers: &[(u32, &wgpu::Buffer)]) -> wgpu::BindGroup {
        let entries: Vec<wgpu::BindGroupEntry> = buffers.iter()
            .map(|&(binding, b)| wgpu::BindGroupEntry { binding, resource: b.as_entire_binding() }).collect();
        self.device.create_bind_group(&wgpu::BindGroupDescriptor { label: None, layout: &p.get_bind_group_layout(0), entries: &entries })
    }

    fn run(&self, encoder: &mut wgpu::CommandEncoder, p: &wgpu::ComputePipeline, buffers: &[(u32, &wgpu::Buffer)], x: usize, y: usize) {
        let group = self.group(p, buffers);
        let mut c = encoder.begin_compute_pass(&Default::default());
        c.set_pipeline(p);
        c.set_bind_group(0, &group, &[]);
        c.dispatch_workgroups(x as u32, y as u32, 1);
    }

    /// Copy the images to the graphics card. enlarge: calculate the enlarged image 2. needed: memory for the whole analysis
    pub fn load(&mut self, images: &Images, enlarge: bool, needed: usize) -> Result<(), String> {
        let (h, w) = images.size();
        (self.h, self.w) = (h, w);
        self.possible(h, w, needed)?;
        self.load_part(images, &self.whole(), enlarge, w)
    }

    /// Copy a part of the images to the graphics card. largest: usual number of pixel columns, for the size of the buffers
    fn load_part(&mut self, images: &Images, part: &Part, enlarge: bool, largest: usize) -> Result<(), String> {
        let h = self.h;
        let parts = [part.a, part.b];
        // pixel columns without margin
        let inside = |(first, n): (usize, usize), pad: usize, w: usize| first.saturating_sub(pad).min(w)..(first + n).saturating_sub(pad).min(w);
        let data = [0, 1].map(|k| match images {
            Images::Small { images, pad, .. } => {
                let columns = inside(parts[k], *pad, images[k].w);
                let d = columns.start * images[k].h..columns.end * images[k].h;
                match images[k].values {
                    Values::U8(all) => (&all[d], 8),
                    Values::U16(all) => (bytes(&all[d]), 16),
                    _ => unreachable!("only 8 and 16 bit images"),
                }
            }
            Images::Grids(grids) => (bytes(&grids[k].d[parts[k].0 * h..(parts[k].0 + parts[k].1) * h]), 32),
        });
        let (upload, starts) = self.upload(&[data[0].0, data[1].0])?;
        let mut encoder = self.device.create_command_encoder(&Default::default());
        let source = if let Images::Small { .. } = images {
            let size = starts[1] + data[1].0.len().next_multiple_of(4); // upload can be larger
            let source = self.buffer("source", size, Use::STORAGE | Use::COPY_DST);
            encoder.copy_buffer_to_buffer(&upload, 0, &source, 0, size as u64);
            Some((source, self.shader("unpack")))
        } else { None };
        for (k, name) in ["a", "b"].into_iter().enumerate() {
            let (first, n) = parts[k];
            let buffer = self.buffer(name, h * n.max(largest) * 4, Use::STORAGE | Use::COPY_DST);
            match (images, &source) {
                (Images::Small { images, pad, low }, Some((source, unpack))) => { // less data, the graphics card adds the margin
                    let p = self.constant(&uints(&[images[k].h, images[k].w, *pad, data[k].1, starts[k] / 4, low.to_bits() as usize, first, n]), Use::UNIFORM);
                    self.run(&mut encoder, unpack, &[(0, &p), (1, source), (3, &buffer)], h.div_ceil(8), n.div_ceil(8));
                }
                _ => encoder.copy_buffer_to_buffer(&upload, starts[k] as u64, &buffer, 0, data[k].0.len() as u64),
            }
        }
        if enlarge {
            let (first, columns) = part.b;
            let (h2, w2) = (2 * (h + 20), 2 * (columns + 20));
            let mut data = uints(&[0, 0, 0, 0, 0, h, self.w, 1, 0, 0, 0, 0, 0, first, columns, 0]);
            data.extend(bytes(&crate::piv::lanczos()));
            let p = self.constant(&data, Use::UNIFORM);
            let big = self.buffer("big", h2 * 2 * (columns.max(largest) + 20) * 4, Use::STORAGE);
            let enlarge = self.shader("enlarge");
            self.run(&mut encoder, &enlarge, &[(0, &p), (1, &self.buffers["b"]), (3, &big)], h2.div_ceil(8), w2.div_ceil(8));
        }
        self.queue.submit([encoder.finish()]);
        Ok(())
    }

    /// Calculate in parts of this size? needed: memory for the whole image. wanted: several workers use the graphics card
    pub fn in_parts(&self, (h, w): (usize, usize), needed: usize, wanted: bool) -> bool {
        h * w > IMAGE_PART && (wanted || self.possible(h, w, needed).is_err())
    }

    fn possible(&self, h: usize, w: usize, needed: usize) -> Result<(), String> {
        let largest = (h * w * 16).max(16 * (h + 20) * (w + 20)) as u64;
        let limits = self.device.limits();
        if largest > limits.max_storage_buffer_binding_size.min(limits.max_buffer_size) {
            return Err("the images are too large for this graphics card".into());
        }
        if needed as f64 > 0.8 * self.info.memory as f64 {
            return Err(format!("too little graphics memory (about {:.1} GB are needed)", needed as f64 / 1e9));
        }
        Ok(())
    }

    /// Own buffer for the transfer: getting new memory for every image pair would take longer than the transfer.
    /// Result: this buffer, first byte of every part
    pub(crate) fn upload(&mut self, data: &[&[u8]]) -> Result<(wgpu::Buffer, Vec<usize>), String> {
        let mut size = 0;
        let starts = data.iter().map(|d| {
            size += d.len().next_multiple_of(4);
            size - d.len().next_multiple_of(4)
        }).collect();
        let upload = self.buffer("upload", size, Use::MAP_WRITE | Use::COPY_SRC);
        let slice = upload.slice(..size as u64);
        slice.map_async(wgpu::MapMode::Write, |_| ());
        self.device.poll(wgpu::PollType::wait_indefinitely()).map_err(|e| e.to_string())?;
        {
            let mut view = slice.get_mapped_range_mut().map_err(|e| e.to_string())?;
            let mut rest = view.slice(..);
            let mut parts = Vec::new();
            for d in data {
                for part in d.chunks(1 << 20) {
                    parts.push((rest.split_off(..part.len()).unwrap(), part));
                }
                rest.split_off(..d.len().next_multiple_of(4) - d.len());
            }
            parts.into_par_iter().for_each(|(mut to, from)| to.copy_from_slice(from));
        }
        upload.unmap();
        Ok((upload, starts))
    }

    /// Image 2 moved by the displacement: buffer "deformed", h x w pixels
    fn deform(&mut self, encoder: &mut wgpu::CommandEncoder, field: &DenseField, x0: usize, w: usize, fine: bool, part: &Part) {
        let h = field.rows.len();
        let uv: Vec<[f32; 2]> = field.u.d.iter().zip(&field.v.d).map(|(&u, &v)| [u, v]).collect();
        let uv = self.constant(bytes(&uv), Use::STORAGE);
        let mut nodes: Vec<[u32; 8]> = Vec::with_capacity(h + w);
        for (first, f) in field.rows.iter().copied().chain((x0..x0 + w).map(|x| field.column_node(x))) {
            let f = f.map(f32::to_bits);
            nodes.push([f[0], f[1], f[2], f[3], first as u32, 0, 0, 0]);
        }
        let nodes = self.constant(bytes(&nodes), Use::STORAGE);
        let p = self.constant(&uints(&[h, w, self.h, self.w, field.y0, x0, fine as usize, field.u.h, 0, 0, part.b.0, 0]), Use::UNIFORM);
        let out = self.buffer("deformed", h * w * 4, Use::STORAGE);
        let deform = self.shader("deform");
        let source = &self.buffers[if fine { "big" } else { "b" }];
        self.run(encoder, &deform, &[(0, &p), (1, source), (2, &out), (3, &nodes), (4, &uv)], h.div_ceil(8), w.div_ceil(8));
    }

    /// Can the least squares matching correlate windows of this size on the graphics card?
    pub fn supports(&self, ia: usize) -> bool {
        self.supports_fft(ia, false)
    }

    /// Can this pass of the FFT algorithm run on the graphics card?
    pub fn supports_fft(&self, ia: usize, linear: bool) -> bool {
        let n = fft_size(ia, linear);
        let limits = self.device.limits();
        ia % 2 == 0 && n * 8 <= limits.max_compute_workgroup_storage_size as usize
            && (n * 16) as u64 <= limits.max_uniform_buffer_binding_size as u64 && (n * n * 8) as u64 <= limits.max_storage_buffer_binding_size
    }

    /// Shaders for the correlation (fast_fft.rs). end: their last part, it depends on the algorithm. Result: key in self.correlate
    fn correlation(&mut self, ia: usize, linear: bool, shifts: usize, name: &str, end: &str) -> String {
        let key = format!("{name} {ia} {linear} {shifts}");
        if self.correlate.contains_key(&key) {
            return key;
        }
        let n = fft_size(ia, linear);
        let fold = !linear && n > ia;
        let memory = self.device.limits().max_compute_workgroup_storage_size as usize;
        let factors = self.constant(bytes(&fast_fft::factors(n)), Use::UNIFORM);
        let new = |module: &wgpu::ShaderModule, name| fast_pipeline(&self.device, module, name);
        let correlation = if let Some(together) = fast_fft::together(ia, n, shifts, memory) {
            let all = fast_module(&self.device, fast_fft::head(ia, n, fold, shifts, together, end) + &fast_fft::small(n));
            Correlation::Small { main: new(&all, "main"), factors, together }
        } else {
            let head = fast_fft::head(ia, n, fold, shifts, 1, end);
            let all = fast_module(&self.device, head.clone() + include_str!("fast_large.wgsl"));
            let per_group = fast_fft::lines_together(n, memory);
            let lines = [fast_fft::Kind::Columns, fast_fft::Kind::Rows, fast_fft::Kind::Back]
                .map(|kind| new(&fast_module(&self.device, fast_fft::lines(n, per_group, kind, &head)), "main"));
            Correlation::Large {
                start: new(&all, "start"), lines, keep: (shifts > 1).then(|| new(&all, "keep_product")), finish: new(&all, "finish"),
                factors, per_group, each: if fold { n } else { ia },
            }
        };
        self.correlate.insert(key.clone(), correlation);
        key
    }

    /// Correlate all windows. key: see correlation. buffers: binding 0 (settings), 2 (image 2), 3 (weights), 5 (results). total: 9 (ensemble)
    #[allow(clippy::too_many_arguments)]
    fn correlate_windows(&mut self, encoder: &mut wgpu::CommandEncoder, key: &str, l: &Layout, n: usize, shifts: usize, buffers: [&wgpu::Buffer; 4], total: Option<&wgpu::Buffer>) {
        let count = l.ny * l.nx;
        let [p, b, weight, out] = buffers;
        let a = self.buffers["a"].clone();
        if let Correlation::Small { main, factors, together } = &self.correlate[key] {
            let mut all = vec![(0, p), (1, &a), (2, b), (3, weight), (5, out)];
            if fast_fft::needs_factors(n) {
                all.push((4, factors));
            }
            all.extend(total.map(|t| (9, t)));
            let groups = count.div_ceil(*together);
            self.run(encoder, main, &all, groups.min(1024), groups.div_ceil(1024));
            return;
        }
        // windows that are calculated together
        let together = (WINDOWS / (n * n * 8)).clamp(1, 1024).min(count);
        let z = &self.buffer("windows", together * n * n * 8, Use::STORAGE);
        let matrix = &self.buffer("matrix", together * n * n * 4, Use::STORAGE);
        let notes = &self.buffer("notes", 1024 * 32, Use::STORAGE);
        let product = &if shifts > 1 { self.buffer("product", together * l.ia * l.ia * 4, Use::STORAGE) } else { self.constant(&[0; 16], Use::STORAGE) };
        let Correlation::Large { start, lines, keep, finish, factors, per_group, each } = &self.correlate[key] else { return };
        for first in (0..count).step_by(together) {
            let number = together.min(count - first);
            let mut now = self.constant(&[0; 16], Use::UNIFORM);
            for shift in 0..shifts {
                now = self.constant(&uints(&[first, shift, number * n]), Use::UNIFORM);
                self.run(encoder, start, &[(0, p), (1, &a), (2, b), (6, &now), (7, notes)], number, 1);
                // image 1 is turned: with zeros around the window, no column is empty
                for (k, each) in [n, n, *each].into_iter().enumerate() {
                    let groups = (number * each).div_ceil(*per_group);
                    let info = self.constant(&uints(&[number * each, each]), Use::UNIFORM);
                    let mut all = vec![(9, z), (10, factors)];
                    match k {
                        0 => all.extend([(0, p), (1, &a), (2, b), (6, &now), (7, notes)]),
                        1 => all.push((8, &info)),
                        _ => all.extend([(8, &info), (11, matrix)]),
                    }
                    self.run(encoder, &lines[k], &all, groups.min(32768), groups.div_ceil(32768));
                }
                if let Some(keep) = keep {
                    self.run(encoder, keep, &[(4, matrix), (6, &now), (8, product)], number, 1);
                }
            }
            let mut all = vec![(3, weight), (4, matrix), (5, out), (6, &now), (7, notes), (8, product)];
            if total.is_none() { // not needed in ensemble.wgsl
                all.push((0, p));
            }
            all.extend(total.map(|t| (9, t)));
            self.run(encoder, finish, &all, number, 1);
            // several short jobs: Windows stops a job on the graphics card after 2 s
            self.queue.submit([std::mem::replace(encoder, self.device.create_command_encoder(&Default::default())).finish()]);
        }
    }

    /// Deform image 2 and correlate all windows. Result: work that must be submitted, buffer with the results
    /// job.l: the windows of this part
    fn deform_and_correlate(&mut self, job: &Job, part: &Part) -> Result<(wgpu::CommandEncoder, wgpu::Buffer), String> {
        let &Job { l, field, spline, weight, last, linear, gauss_2d, shifts, ensemble } = job;
        let (ih, n) = (self.h, l.ny * l.nx);
        let mut encoder = self.device.create_command_encoder(&Default::default());
        let (mut second, mut by, mut bx, mut bh, mut layer) = ("b", l.y0, l.x0 - part.b.0, ih, 0);
        if let Some((u, v)) = field {
            let (h, w) = ((l.ny + 1) * l.step, (l.nx + 1) * l.step);
            layer = h * w;
            if (layer * shifts.len() * 4) as u64 > self.device.limits().max_storage_buffer_binding_size {
                return Err("the images are too large for this graphics card".into());
            }
            let uv: Vec<[f32; 2]> = u.d.iter().zip(&v.d).map(|(&u, &v)| [u, v]).collect();
            let uv = self.constant(bytes(&uv), Use::STORAGE);
            let out = self.buffer("deformed", layer * shifts.len() * 4, Use::STORAGE);
            let displace = self.shader("displace");
            for (k, &(dy, dx)) in shifts.iter().enumerate() {
                let mut data = uints(&[l.step, l.ny, u.w, l.y0.wrapping_add_signed(dy), l.x0.wrapping_add_signed(dx), ih, self.w, spline as usize, h, w, k * layer, ensemble.is_some() as usize,
                    part.column, part.b.0, part.b.1, 0]);
                data.extend(bytes(&crate::piv::lanczos()));
                let p = self.constant(&data, Use::UNIFORM);
                let source = &self.buffers[if spline { "big" } else { "b" }];
                self.run(&mut encoder, &displace, &[(0, &p), (1, source), (2, &uv), (3, &out)], h.div_ceil(8), w.div_ceil(8));
            }
            (second, by, bx, bh) = ("deformed", 0, 0, h);
        }
        let mut data = uints(&[l.step, l.ny, l.nx, l.y0, l.x0 - part.a.0, ih, by, bx, bh, field.is_none() as usize, last as usize, weight.is_some() as usize, gauss_2d as usize, ensemble.unwrap_or(1.0).to_bits() as usize]);
        // start of the shifted windows in both images. Negative numbers: the unsigned addition in the shader overflows, that is correct
        let mut starts = [[0u32; 4]; 5];
        for (k, (s, &(dy, dx))) in starts.iter_mut().zip(shifts).enumerate() {
            let shifted = |h: usize| (dy + dx * h as isize) as u32;
            *s = [shifted(ih), if field.is_some() { (k * layer) as u32 } else { shifted(bh) }, 0, 0];
        }
        data.extend(bytes(&starts));
        let p = self.constant(&data, Use::UNIFORM);
        let weight = self.constant(bytes(weight.unwrap_or(&[0.0])), Use::STORAGE);
        let size = fft_size(l.ia, linear);
        let second = self.buffers[second].clone();
        let (out, total, name, end) = if ensemble.is_some() {
            (self.ensemble_buffer("ensemble sums")?, Some(self.ensemble_buffer("total")?), "ensemble", include_str!("ensemble.wgsl"))
        } else {
            (self.buffer("vectors", 2 * n * 16, Use::STORAGE | Use::COPY_SRC), None, "fft", include_str!("fft_peaks.wgsl"))
        };
        let key = self.correlation(l.ia, linear, shifts.len(), name, end);
        self.correlate_windows(&mut encoder, &key, l, size, shifts.len(), [&p, &second, &weight, &out], total.as_ref());
        Ok((encoder, out))
    }

    fn whole(&self) -> Part {
        Part { column: 0, a: (0, self.w), b: (0, self.w) }
    }

    /// One pass of the FFT algorithm. in_parts: the images, if they are calculated in parts. None: load has copied them
    pub fn fft_multi_pass(&mut self, job: &Job, in_parts: Option<&Images>) -> Result<Vec<Vector>, String> {
        let Some(images) = in_parts else { return self.correlate_part(job, &self.whole()) };
        let (_, w) = images.size();
        let l = job.l;
        let shift = job.shifts.iter().map(|s| s.1.unsigned_abs()).max().unwrap_or(0);
        // smallest and largest displacement in every column of vectors
        let limits: Vec<(f32, f32)> = job.field.map_or(Vec::new(), |(u, _)| (0..l.nx).map(|x| range(u.col(x))).collect());
        let mut all = Vec::with_capacity(l.ny * l.nx);
        self.in_steps(images, l.nx, l.step, job.spline && job.field.is_some(), |column, columns| {
            let first = (l.x0 + column * l.step) as isize - shift as isize;
            let end = (l.x0 + (column + columns - 1) * l.step + l.ia + shift) as isize;
            // the displacement is interpolated between this part and the next columns
            let moved = if limits.is_empty() { None } else {
                Some(limits[column.saturating_sub(1)..(column + columns + 1).min(l.nx)].iter().fold((0.0f32, 0.0f32), |(lo, hi), v| (v.0.min(lo), v.1.max(hi))))
            };
            Part::new(column, first, end, moved, w)
        }, |card, part, columns| {
            let l = Layout { nx: columns, x0: l.x0 + part.column * l.step, ..*l };
            all.extend(card.correlate_part(&Job { l: &l, ..*job }, part)?);
            Ok(())
        })?;
        Ok(all)
    }

    /// Calculate the columns of vectors (number: nx) in parts that are as large as possible. part: pixels that some columns of vectors need
    /// (first one, number). calculate: part, number of columns
    fn in_steps(&mut self, images: &Images, nx: usize, step: usize, enlarge: bool, part: impl Fn(usize, usize) -> Part,
        mut calculate: impl FnMut(&mut Card, &Part, usize) -> Result<(), String>) -> Result<(), String> {
        (self.h, self.w) = images.size();
        let h = self.h;
        let largest = IMAGE_PART / h; // pixel columns
        let mut column = 0;
        while column < nx {
            let pixels = |columns: usize| { let p = part(column, columns); p.a.1.max(p.b.1) };
            let mut columns = (largest / step).clamp(1, nx - column);
            while columns > 1 && pixels(columns) > largest {
                columns -= 1;
            }
            let part = part(column, columns);
            self.possible(h, part.a.1.max(part.b.1).max(largest), 0)?;
            self.load_part(images, &part, enlarge, largest)?;
            calculate(self, &part, columns)?;
            column += columns;
        }
        Ok(())
    }

    fn correlate_part(&mut self, job: &Job, part: &Part) -> Result<Vec<Vector>, String> {
        let (l, n) = (job.l, job.l.ny * job.l.nx);
        let (encoder, out) = self.deform_and_correlate(job, part)?;
        let all = self.read(encoder, &[out], 2 * n).remove(0);
        let limit = l.ia as f32 / 2.0;
        Ok((0..n).map(|i| {
            let d = all[i].map(|d| if d <= limit { d } else { f32::NAN }); // too large, or no result
            [d[0], d[1], d[2], d[3], all[n + i][0]]
        }).collect())
    }

    /// New pass of the ensemble correlation: sums = 0. n: size of a correlation matrix
    pub fn ensemble_start(&mut self, windows: usize, n: usize) -> Result<(), String> {
        let limits = self.device.limits();
        if (windows * n * 4) as u64 > limits.max_storage_buffer_binding_size.min(limits.max_buffer_size) {
            return Err("the correlation matrices are too large for this graphics card".into());
        }
        let mut encoder = self.device.create_command_encoder(&Default::default());
        for (name, size) in [("total", windows * n * 4), ("ensemble sums", windows * 16)] {
            let buffer = self.buffer(name, size, Use::STORAGE | Use::COPY_SRC | Use::COPY_DST);
            encoder.clear_buffer(&buffer, 0, None);
        }
        self.queue.submit([encoder.finish()]);
        Ok(())
    }

    /// Add an image pair. Does not wait until the graphics card is ready
    pub fn ensemble_add(&mut self, job: &Job) -> Result<(), String> {
        let (encoder, _) = self.deform_and_correlate(job, &self.whole())?;
        self.queue.submit([encoder.finish()]);
        Ok(())
    }

    /// Correlation matrices (n values each) and sums of some windows
    pub fn ensemble_read<T>(&mut self, first: usize, windows: usize, n: usize, f: impl FnOnce(&[f32], &[[f32; 4]]) -> T) -> Result<T, String> {
        let encoder = self.device.create_command_encoder(&Default::default());
        let (total, sums) = (self.ensemble_buffer("total")?, self.ensemble_buffer("ensemble sums")?);
        self.download(encoder, &[(&total, first * n * 4, windows * n * 4), (&sums, first * 16, windows * 16)], |all| {
            let (total, sums) = all.split_at(windows * n * 4);
            f(bytemuck::cast_slice(total), bytemuck::cast_slice(sums))
        })
    }

    fn ensemble_buffer(&self, name: &str) -> Result<wgpu::Buffer, String> {
        self.buffers.get(name).cloned().ok_or("the memory was given back".into())
    }

    /// Submit the work, wait, and do something with parts of the results: (buffer, first byte, number of bytes), one after the other
    pub(crate) fn download<T>(&mut self, mut encoder: wgpu::CommandEncoder, parts: &[(&wgpu::Buffer, usize, usize)], f: impl FnOnce(&[u8]) -> T) -> Result<T, String> {
        let size = parts.iter().map(|p| p.2).sum();
        let read = self.buffer("read", size, Use::MAP_READ | Use::COPY_DST);
        let mut to = 0;
        for &(source, first, size) in parts {
            encoder.copy_buffer_to_buffer(source, first as u64, &read, to, size as u64);
            to += size as u64;
        }
        self.queue.submit([encoder.finish()]);
        let slice = read.slice(..size as u64);
        slice.map_async(wgpu::MapMode::Read, |_| ());
        self.device.poll(wgpu::PollType::wait_indefinitely()).map_err(|e| e.to_string())?;
        let result = f(&slice.get_mapped_range().map_err(|e| e.to_string())?);
        read.unmap();
        Ok(result)
    }

    /// Give the memory of the ensemble correlation back
    pub fn ensemble_stop(&mut self) {
        self.buffers.remove("total");
        self.buffers.remove("ensemble sums");
    }

    /// One FFT pass of the least squares matching: first and second peak of all windows. field: displacement for the deformation (not in the first pass).
    /// in_parts: see fft_multi_pass
    pub fn fft_pass(&mut self, l: &Layout, field: Option<&DenseField>, weight: Option<&[f32]>, last: bool, in_parts: Option<&Images>) -> Result<Vec<[f32; 4]>, String> {
        let Some(images) = in_parts else { return Ok(self.fft_pass_part(l, field, weight, last, &self.whole())) };
        let (_, w) = images.size();
        let mut all = Vec::with_capacity(l.ny * l.nx);
        self.in_steps(images, l.nx, l.step, last && field.is_some(), |column, columns| {
            let first = l.x0 + column * l.step;
            let end = first + (columns - 1) * l.step + l.ia;
            Part::new(column, first as isize, end as isize, field.map(|f| displacement_limits(f, first, end)), w)
        }, |card, part, columns| {
            let l = Layout { nx: columns, x0: l.x0 + part.column * l.step, ..*l };
            all.extend(card.fft_pass_part(&l, field, weight, last, part));
            Ok(())
        })?;
        Ok(all)
    }

    fn fft_pass_part(&mut self, l: &Layout, field: Option<&DenseField>, weight: Option<&[f32]>, last: bool, part: &Part) -> Vec<[f32; 4]> {
        let n = l.ny * l.nx;
        let ia = l.ia;
        let mut encoder = self.device.create_command_encoder(&Default::default());
        let (mut second, mut by, mut bx, mut bh) = ("b", l.y0, l.x0 - part.b.0, self.h);
        if let Some(field) = field {
            self.deform(&mut encoder, field, l.x0, (l.nx - 1) * l.step + ia, last, part);
            (second, by, bx, bh) = ("deformed", 0, 0, field.rows.len());
        }
        let mut data = uints(&[l.step, l.ny, l.nx, l.y0, l.x0 - part.a.0, self.h, by, bx, bh, field.is_none() as usize, last as usize, weight.is_some() as usize, 0, 1f32.to_bits() as usize]);
        data.resize(144, 0); // the rest of Pass in fast_windows.wgsl is not needed
        let p = self.constant(&data, Use::UNIFORM);
        let weight = self.constant(bytes(weight.unwrap_or(&[0.0])), Use::STORAGE);
        let out = self.buffer("vectors", n * 16, Use::STORAGE | Use::COPY_SRC);
        let key = self.correlation(ia, false, 1, "lsm", include_str!("lsm_peaks.wgsl"));
        let second = self.buffers[second].clone();
        self.correlate_windows(&mut encoder, &key, l, fft_size(ia, false), 1, [&p, &second, &weight, &out], None);
        self.read(encoder, &[out], n).remove(0)
    }

    /// Submit the work, wait, and get the results. 1e30 = no result
    fn read(&mut self, encoder: wgpu::CommandEncoder, sources: &[wgpu::Buffer], n: usize) -> Vec<Vec<[f32; 4]>> {
        let parts: Vec<_> = sources.iter().map(|s| (s, 0, n * 16)).collect();
        self.download(encoder, &parts, |all| {
            let all: &[[f32; 4]] = bytemuck::cast_slice(all);
            all.chunks_exact(n).map(|part| part.iter().map(|v| v.map(|a| if a.abs() < 1e29 { a } else { f32::NAN })).collect()).collect()
        }).unwrap()
    }

    /// lsm::local_norm of image 1 ("a") or of the deformed image 2
    fn light(&mut self, encoder: &mut wgpu::CommandEncoder, from: &'static str, to: &'static str, n: usize, constant: bool, w: usize) {
        let h = self.h;
        let p = self.constant(&uints(&[h, w, h, w, 0, 0, 0, 0, n, constant as usize]), Use::UNIFORM);
        let sums = self.buffer("sums", h * w * 8, Use::STORAGE);
        let out = self.buffer(to, h * w * 4, Use::STORAGE);
        let (light_sums, light) = (self.shader("light_sums"), self.shader("light"));
        let source = &self.buffers[from];
        self.run(encoder, &light_sums, &[(0, &p), (1, source), (5, &sums)], h.div_ceil(8), w.div_ceil(8));
        self.run(encoder, &light, &[(0, &p), (1, source), (2, &out), (5, &sums)], h.div_ceil(8), w.div_ceil(8));
    }

    /// Before the matching of the whole image, or of every part: image 1 and the mask
    pub fn start_matching(&mut self, matching: &Matching, part: Option<&Part>) {
        let whole = self.whole();
        let (first, w) = part.unwrap_or(&whole).a;
        let mut m: Vec<u8> = matching.masked.map_or(Vec::new(), |m| m[first * self.h..(first + w) * self.h].iter().map(|&m| m as u8).collect());
        m.resize(m.len().next_multiple_of(4).max(4), 0);
        let buffer = self.buffer("masked", m.len(), Use::STORAGE | Use::COPY_DST);
        self.queue.write_buffer(&buffer, 0, &m);
        let mut encoder = self.device.create_command_encoder(&Default::default());
        self.light(&mut encoder, "a", "light_a", matching.light, matching.constant, w);
        self.queue.submit([encoder.finish()]);
    }

    /// One pass of the matching: [du dv variance r] for every window size. in_parts: see fft_multi_pass (None: start_matching was called, too)
    pub fn matching(&mut self, field: &DenseField, matching: &Matching, in_parts: Option<&Images>) -> Result<Vec<Vec<[f32; 4]>>, String> {
        let nx = matching.xr.n;
        let Some(images) = in_parts else { return Ok(self.matching_part(field, matching, &self.whole(), nx)) };
        let (_, w) = images.size();
        let mut all = vec![Vec::with_capacity(matching.yr.n * nx); matching.windows.len()];
        let around = (matching.light / 2 + 3) as isize; // for the correction of uneven light and the gradients
        self.in_steps(images, nx, matching.xr.step, true, |column, columns| {
            let (mut first, mut end) = (w, 0);
            for (bin, _, wx) in matching.windows {
                let last = &wx[column + columns - 1];
                first = first.min(wx[column].first * bin);
                end = end.max((last.first + last.k[0].len()) * bin);
            }
            let first = (first as isize - around).max(0) / 2 * 2; // sums of 2 x 2 pixels: even
            let end = (end as isize + around).min(w as isize);
            Part::new(column, first, end, Some(displacement_limits(field, first as usize, end as usize)), w)
        }, |card, part, columns| {
            card.start_matching(matching, Some(part));
            for (all, one) in all.iter_mut().zip(card.matching_part(field, matching, part, columns)) {
                all.extend(one);
            }
            Ok(())
        })?;
        Ok(all)
    }

    /// nx: number of columns of vectors in this part
    fn matching_part(&mut self, field: &DenseField, matching: &Matching, part: &Part, nx: usize) -> Vec<Vec<[f32; 4]>> {
        const NAMES: [&str; 3] = ["result 1", "result 2", "result 3"];
        let &Matching { light, constant, windows, yr, .. } = matching;
        let masked = matching.masked.is_some();
        let (h, (x0, w), ny) = (self.h, part.a, yr.n);
        let mut encoder = self.device.create_command_encoder(&Default::default());
        self.deform(&mut encoder, field, x0, w, true, part);
        self.light(&mut encoder, "deformed", "light_b", light, constant, w);
        let p = self.constant(&uints(&[h, w, h, w, 0, 0, 0, 0, 0, masked as usize]), Use::UNIFORM);
        let pixels = self.buffer("pixels", h * w * 16, Use::STORAGE);
        let gradients = self.shader("gradients");
        self.run(&mut encoder, &gradients, &[(0, &p), (1, &self.buffers["light_a"]), (6, &self.buffers["light_b"]),
            (7, &self.buffers["masked"]), (8, &pixels)], h.div_ceil(8), w.div_ceil(8));
        self.queue.submit([encoder.finish()]);

        let limit = PART.min(self.device.limits().max_storage_buffer_binding_size as usize);
        let mut encoder = self.device.create_command_encoder(&Default::default());
        let mut results = Vec::new();
        let (vertical, solve) = (self.shader("vertical"), self.shader("solve"));
        for (k, (bin, wy, wx)) in windows.iter().enumerate() {
            let table = |all: &[Weights], start: usize| {
                let len = all.iter().map(|w| w.k[0].len()).max().unwrap();
                let (mut meta, mut values) = (Vec::new(), Vec::new());
                for w in all {
                    meta.push([(w.first - start) as u32, w.k[0].len() as u32, w.sum.to_bits(), 0]);
                    values.extend((0..len).map(|j| if j < w.k[0].len() { [w.k[0][j], w.k[1][j], w.k[2][j], 0.0] } else { [0.0; 4] }));
                }
                (self.constant(bytes(&meta), Use::STORAGE), self.constant(bytes(&values), Use::STORAGE), len)
            };
            let (my, ky, ly) = table(wy, 0);
            let (mx, kx, lx) = table(&wx[part.column..part.column + nx], x0 / bin);
            let columns = w.div_ceil(*bin);
            let rows = (limit / (columns * COMBOS * 4)).clamp(1, ny);
            let sums = self.buffer("part", rows * columns * COMBOS * 4, Use::STORAGE);
            let out = self.buffer(NAMES[k], ny * nx * 16, Use::STORAGE | Use::COPY_SRC);
            for first in (0..ny).step_by(rows) {
                let rows = rows.min(ny - first);
                let p = self.constant(&uints(&[h, w, *bin, columns, rows, first, ny, ly, lx, masked as usize]), Use::UNIFORM);
                self.run(&mut encoder, &vertical, &[(0, &p), (1, &pixels), (2, &my), (3, &ky), (4, &sums)], rows.div_ceil(8), columns.div_ceil(8));
                self.run(&mut encoder, &solve, &[(0, &p), (2, &my), (4, &sums), (5, &mx), (6, &kx), (7, &out)], rows.div_ceil(8), nx.div_ceil(8));
            }
            // several short jobs: Windows stops a job on the graphics card after 2 s
            self.queue.submit([std::mem::replace(&mut encoder, self.device.create_command_encoder(&Default::default())).finish()]);
            results.push(out);
        }
        self.read(encoder, &results, ny * nx)
    }
}

/// Size of the FFT on the graphics card. linear: with zeros around the windows, at least 1.5 x the size
fn fft_size(ia: usize, linear: bool) -> usize {
    let n = (3 * ia / 2).next_power_of_two();
    if !linear { fast_fft::periodic_size(ia) } else if n > 64 && n / 4 * 3 >= 3 * ia / 2 { n / 4 * 3 } else { n }
}

fn pipeline(device: &wgpu::Device, module: &wgpu::ShaderModule, entry: &str) -> wgpu::ComputePipeline {
    device.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
        label: Some(entry), layout: None, module, entry_point: Some(entry), compilation_options: Default::default(), cache: None,
    })
}

/// The shaders of fast_fft.rs without two safety functions of wgpu that cost time: all loops end by themselves, and the memory of a
/// workgroup is always written before it is read
fn fast_module(device: &wgpu::Device, code: String) -> wgpu::ShaderModule {
    let checks = wgpu::ShaderRuntimeChecks { force_loop_bounding: false, ..wgpu::ShaderRuntimeChecks::checked() };
    unsafe { device.create_shader_module_trusted(wgpu::ShaderModuleDescriptor { label: None, source: wgpu::ShaderSource::Wgsl(code.into()) }, checks) }
}
fn fast_pipeline(device: &wgpu::Device, module: &wgpu::ShaderModule, entry: &str) -> wgpu::ComputePipeline {
    device.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
        label: Some(entry), layout: None, module, entry_point: Some(entry),
        compilation_options: wgpu::PipelineCompilationOptions { zero_initialize_workgroup_memory: false, ..Default::default() }, cache: None,
    })
}
