use std::time::Duration;

use smithay::{
    backend::{
        allocator::Fourcc,
        renderer::{
            Color32F, ImportAll, ImportMem, RendererSuper,
            damage::{Error as DamageTrackerError, OutputDamageTracker, RenderOutputResult},
            element::{
                Element, Id, Kind, RenderElement, UnderlyingStorage,
                memory::{MemoryRenderBuffer, MemoryRenderBufferRenderElement},
                surface::{WaylandSurfaceRenderElement, render_elements_from_surface_tree},
            },
            gles::{GlesError, GlesFrame, GlesRenderer, GlesTarget},
            utils::{CommitCounter, DamageSet, OpaqueRegions},
        },
    },
    desktop::space::{SpaceRenderElements, space_render_elements},
    desktop::{Window, layer_map_for_output},
    input::pointer::CursorImageStatus,
    output::Output,
    utils::{Buffer as BufferCoords, Logical, Physical, Point, Rectangle, Scale, Transform},
};

use crate::{config::build_cursor_rgba, state::BlackspaceState};

smithay::backend::renderer::element::render_elements! {
    pub CursorRenderElement<R> where R: ImportMem + ImportAll;
    Surface=WaylandSurfaceRenderElement<R>,
    Memory=MemoryRenderBufferRenderElement<R>,
}

pub enum BlackspaceRenderElements {
    Cursor(CursorRenderElement<GlesRenderer>),
    Space(SpaceRenderElements<GlesRenderer, WaylandSurfaceRenderElement<GlesRenderer>>),
}

impl Element for BlackspaceRenderElements {
    fn id(&self) -> &Id {
        match self {
            Self::Cursor(e) => e.id(),
            Self::Space(e) => e.id(),
        }
    }

    fn current_commit(&self) -> CommitCounter {
        match self {
            Self::Cursor(e) => e.current_commit(),
            Self::Space(e) => e.current_commit(),
        }
    }

    fn location(&self, scale: Scale<f64>) -> Point<i32, Physical> {
        match self {
            Self::Cursor(e) => e.location(scale),
            Self::Space(e) => e.location(scale),
        }
    }

    fn src(&self) -> Rectangle<f64, BufferCoords> {
        match self {
            Self::Cursor(e) => e.src(),
            Self::Space(e) => e.src(),
        }
    }

    fn transform(&self) -> Transform {
        match self {
            Self::Cursor(e) => e.transform(),
            Self::Space(e) => e.transform(),
        }
    }

    fn geometry(&self, scale: Scale<f64>) -> Rectangle<i32, Physical> {
        match self {
            Self::Cursor(e) => e.geometry(scale),
            Self::Space(e) => e.geometry(scale),
        }
    }

    fn damage_since(&self, scale: Scale<f64>, commit: Option<CommitCounter>) -> DamageSet<i32, Physical> {
        match self {
            Self::Cursor(e) => e.damage_since(scale, commit),
            Self::Space(e) => e.damage_since(scale, commit),
        }
    }

    fn opaque_regions(&self, scale: Scale<f64>) -> OpaqueRegions<i32, Physical> {
        match self {
            Self::Cursor(e) => e.opaque_regions(scale),
            Self::Space(e) => e.opaque_regions(scale),
        }
    }

    fn alpha(&self) -> f32 {
        match self {
            Self::Cursor(e) => e.alpha(),
            Self::Space(e) => e.alpha(),
        }
    }

    fn kind(&self) -> Kind {
        match self {
            Self::Cursor(e) => e.kind(),
            Self::Space(e) => e.kind(),
        }
    }
}

impl RenderElement<GlesRenderer> for BlackspaceRenderElements {
    fn draw(
        &self,
        frame: &mut GlesFrame<'_, '_>,
        src: Rectangle<f64, BufferCoords>,
        dst: Rectangle<i32, Physical>,
        damage: &[Rectangle<i32, Physical>],
        opaque_regions: &[Rectangle<i32, Physical>],
    ) -> Result<(), <GlesRenderer as RendererSuper>::Error> {
        match self {
            Self::Cursor(e) => e.draw(frame, src, dst, damage, opaque_regions),
            Self::Space(e) => e.draw(frame, src, dst, damage, opaque_regions),
        }
    }

    fn underlying_storage(&self, renderer: &mut GlesRenderer) -> Option<UnderlyingStorage<'_>> {
        match self {
            Self::Cursor(e) => e.underlying_storage(renderer),
            Self::Space(e) => e.underlying_storage(renderer),
        }
    }
}

pub struct CursorSprite {
    buffer: MemoryRenderBuffer,
}

impl CursorSprite {
    pub fn new() -> Self {
        let (w, h, rgba) = build_cursor_rgba();
        let buffer = MemoryRenderBuffer::from_slice(
            &rgba,
            Fourcc::Abgr8888,
            (w as i32, h as i32),
            1,
            Transform::Normal,
            None,
        );
        Self { buffer }
    }

    pub fn elements(
        &self,
        renderer: &mut GlesRenderer,
        pos: Point<f64, Logical>,
        scale: Scale<f64>,
        status: &CursorImageStatus,
    ) -> Vec<CursorRenderElement<GlesRenderer>> {
        match status {
            CursorImageStatus::Hidden => Vec::new(),
            CursorImageStatus::Named(_) => {
                match MemoryRenderBufferRenderElement::from_buffer(
                    renderer,
                    pos.to_physical_precise_round::<f64, f64>(scale),
                    &self.buffer,
                    None,
                    None,
                    None,
                    Kind::Cursor,
                ) {
                    Ok(el) => vec![CursorRenderElement::Memory(el)],
                    Err(_) => Vec::new(),
                }
            }
            CursorImageStatus::Surface(surf) => {
                let mut loc = pos;
                smithay::wayland::compositor::with_states(surf, |states| {
                    if let Some(hotspot) = states
                        .data_map
                        .get::<smithay::input::pointer::CursorImageSurfaceData>()
                    {
                        let hs = hotspot.lock().unwrap_or_else(|e| e.into_inner()).hotspot;
                        loc.x -= hs.x as f64;
                        loc.y -= hs.y as f64;
                    }
                });
                render_elements_from_surface_tree(
                    renderer,
                    surf,
                    loc.to_physical_precise_round(scale),
                    scale,
                    1.0,
                    Kind::Cursor,
                )
            }
        }
    }
}

pub fn build_scene_elements(
    output: &Output,
    state: &BlackspaceState,
    renderer: &mut GlesRenderer,
    cursor_sprite: &CursorSprite,
) -> Vec<BlackspaceRenderElements> {
    let scale = Scale::from(output.current_scale().fractional_scale());
    let output_loc = state
        .space
        .output_geometry(output)
        .map(|g| g.loc.to_f64())
        .unwrap_or_default();
    let local_cursor = state.pointer_location - output_loc;
    let cursor_els = cursor_sprite.elements(renderer, local_cursor, scale, &state.cursor_status);
    let space_els =
        space_render_elements::<GlesRenderer, Window, _>(renderer, [&state.space], output, 1.0)
            .unwrap_or_default();

    let mut elements = Vec::with_capacity(cursor_els.len() + space_els.len());
    elements.extend(cursor_els.into_iter().map(BlackspaceRenderElements::Cursor));
    elements.extend(space_els.into_iter().map(BlackspaceRenderElements::Space));
    elements
}

pub fn render_blackspace_output<'d>(
    output: &Output,
    state: &BlackspaceState,
    renderer: &mut GlesRenderer,
    framebuffer: &mut GlesTarget<'_>,
    age: usize,
    damage_tracker: &'d mut OutputDamageTracker,
    cursor_sprite: &CursorSprite,
) -> Result<RenderOutputResult<'d>, DamageTrackerError<GlesError>> {
    let elements = build_scene_elements(output, state, renderer, cursor_sprite);
    damage_tracker.render_output(
        renderer,
        framebuffer,
        age,
        &elements,
        Color32F::new(0.0, 0.0, 0.0, 1.0), // Pure OLED #000000 Blackspace void
    )
}

pub fn send_output_frames(state: &BlackspaceState, output: &Output) {
    let time = state.start_time.elapsed();
    let throttle = Some(Duration::from_millis(16));
    for window in state.space.elements() {
        window.send_frame(output, time, throttle, |_, _| Some(output.clone()));
    }
    let layer_map = layer_map_for_output(output);
    for layer in layer_map.layers() {
        layer.send_frame(output, time, throttle, |_, _| Some(output.clone()));
    }
}
