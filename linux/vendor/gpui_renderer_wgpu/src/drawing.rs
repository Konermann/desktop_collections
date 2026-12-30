// Desktop Collections addition under Apache-2.0.
//! Something in a picture that the graphics card draws as the app says, in the place of a rectangle.

use gpui::{Bounds, ScaledPixels, Scene};
use gpui_util::collections::FxHashMap;

/// A rectangle of the picture that has a shader of its own.
#[derive(Clone, Debug)]
pub struct Drawing {
    /// The position of the rectangle in the list of all rectangles. What lies above that also lies above
    /// the drawing.
    pub quad: usize,
    pub opacity: f32,
    /// See `drawing.wgsl`.
    pub shader: &'static str,
    /// What the shader needs to know.
    pub numbers: Vec<[f32; 4]>,
}

impl Drawing {
    /// Everything that goes to the graphics card.
    pub(crate) fn records(&self, scene: &Scene) -> Option<Vec<[f32; 4]>> {
        let quad = scene.quads.get(self.quad)?;
        let area = |bounds: Bounds<ScaledPixels>| {
            let (origin, size) = (bounds.origin, bounds.size);
            [origin.x.0, origin.y.0, size.width.0, size.height.0]
        };
        let mut records = Vec::with_capacity(3 + self.numbers.len());
        records.push(area(quad.bounds));
        records.push(area(quad.content_mask.bounds));
        records.push([self.opacity, 0.0, 0.0, 0.0]);
        records.extend_from_slice(&self.numbers);
        Some(records)
    }
}

pub(crate) fn source(shader: &str, uses_texture: bool) -> String {
    let numbers = if uses_texture {
        include_str!("drawing_webgl.wgsl")
    } else {
        include_str!("drawing_storage.wgsl")
    };
    [include_str!("drawing.wgsl"), numbers, shader].concat()
}

/// What is wrong with the shader of a drawing. Without this check, the window would only notice it when it
/// opens.
pub fn check_shader(shader: &str) -> Result<(), String> {
    use wgpu::naga::front::wgsl;
    use wgpu::naga::valid::{Capabilities, ValidationFlags, Validator};
    for uses_texture in [false, true] {
        let source = source(shader, uses_texture);
        let module = wgsl::parse_str(&source).map_err(|error| error.emit_to_string(&source))?;
        Validator::new(ValidationFlags::all(), Capabilities::empty())
            .validate(&module)
            .map_err(|error| error.emit_to_string(&source))?;
    }
    Ok(())
}

/// What all drawings of a surface have in common.
#[derive(Clone, Copy)]
pub(crate) struct Target {
    pub format: wgpu::TextureFormat,
    pub premultiplied_alpha: bool,
    pub depth: wgpu::TextureFormat,
    /// Whether the numbers are in a texture, because the graphics card has no other place for them.
    pub uses_texture: bool,
}

/// Every shader is compiled once.
#[derive(Default)]
pub(crate) struct DrawingPipelines(
    FxHashMap<(wgpu::TextureFormat, bool, usize), wgpu::RenderPipeline>,
);

impl DrawingPipelines {
    /// - `layouts`: those of the globals and of the numbers
    pub fn get(
        &mut self,
        device: &wgpu::Device,
        layouts: [&wgpu::BindGroupLayout; 2],
        target: Target,
        shader: &'static str,
    ) -> wgpu::RenderPipeline {
        let key = (target.format, target.premultiplied_alpha, shader.as_ptr() as usize);
        let pipeline = self.0.entry(key);
        pipeline
            .or_insert_with(|| Self::create(device, layouts, target, shader))
            .clone()
    }

    fn create(
        device: &wgpu::Device,
        layouts: [&wgpu::BindGroupLayout; 2],
        target: Target,
        shader: &str,
    ) -> wgpu::RenderPipeline {
        let module = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("drawing_shader"),
            source: wgpu::ShaderSource::Wgsl(source(shader, target.uses_texture).into()),
        });
        let layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("drawing_layout"),
            bind_group_layouts: &layouts.map(Some),
            immediate_size: 0,
        });
        let blend = if target.premultiplied_alpha {
            wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING
        } else {
            wgpu::BlendState::ALPHA_BLENDING
        };
        device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("drawing"),
            layout: Some(&layout),
            vertex: wgpu::VertexState {
                module: &module,
                entry_point: Some("vs_drawing"),
                buffers: &[],
                compilation_options: wgpu::PipelineCompilationOptions::default(),
            },
            fragment: Some(wgpu::FragmentState {
                module: &module,
                entry_point: Some("fs_drawing"),
                targets: &[Some(wgpu::ColorTargetState {
                    format: target.format,
                    blend: Some(blend),
                    write_mask: wgpu::ColorWrites::ALL,
                })],
                compilation_options: wgpu::PipelineCompilationOptions::default(),
            }),
            primitive: wgpu::PrimitiveState {
                topology: wgpu::PrimitiveTopology::TriangleStrip,
                ..wgpu::PrimitiveState::default()
            },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: target.depth,
                depth_write_enabled: Some(false),
                depth_compare: Some(wgpu::CompareFunction::Greater),
                stencil: wgpu::StencilState::default(),
                bias: wgpu::DepthBiasState::default(),
            }),
            multisample: wgpu::MultisampleState::default(),
            multiview_mask: None,
            cache: None,
        })
    }
}
