use crate::fonts::{FontEngine, GlyphKey};
use crate::icons::IconCache;
use crate::render::DrawCmd;
use crate::theme::Rgba;
use std::collections::HashMap;
use std::ffi::{c_char, c_int, c_uint, c_void, CStr};

// ---- EGL / GLES2 constants ----
const EGL_NO_DISPLAY: *mut c_void = std::ptr::null_mut();
const EGL_NO_CONTEXT: *mut c_void = std::ptr::null_mut();
const EGL_NO_SURFACE: *mut c_void = std::ptr::null_mut();
const EGL_NONE: i32 = 0x3038;
const EGL_RED_SIZE: i32 = 0x3024;
const EGL_GREEN_SIZE: i32 = 0x3023;
const EGL_BLUE_SIZE: i32 = 0x3022;
const EGL_ALPHA_SIZE: i32 = 0x3021;
const EGL_SURFACE_TYPE: i32 = 0x3033;
const EGL_WINDOW_BIT: i32 = 0x0004;
const EGL_RENDERABLE_TYPE: i32 = 0x3040;
const EGL_OPENGL_ES2_BIT: i32 = 0x0004;
const EGL_OPENGL_ES_API: u32 = 0x30A0;
const EGL_CONTEXT_CLIENT_VERSION: i32 = 0x3098;

const GL_COLOR_BUFFER_BIT: u32 = 0x00004000;
const GL_TRIANGLES: u32 = 0x0004;
const GL_TRIANGLE_STRIP: u32 = 0x0005;
const GL_BLEND: u32 = 0x0BE2;
const GL_SCISSOR_TEST: u32 = 0x0C11;
const GL_ONE: u32 = 1;
const GL_ONE_MINUS_SRC_ALPHA: u32 = 0x0303;
const GL_FLOAT: u32 = 0x1406;
const GL_UNSIGNED_BYTE: u32 = 0x1401;
const GL_ARRAY_BUFFER: u32 = 0x8892;
const GL_DYNAMIC_DRAW: u32 = 0x88E8;
const GL_FRAGMENT_SHADER: u32 = 0x8B30;
const GL_VERTEX_SHADER: u32 = 0x8B31;
const GL_COMPILE_STATUS: u32 = 0x8B81;
const GL_LINK_STATUS: u32 = 0x8B82;
const GL_TEXTURE_2D: u32 = 0x0DE1;
const GL_TEXTURE0: u32 = 0x84C0;
const GL_TEXTURE_MIN_FILTER: u32 = 0x2801;
const GL_TEXTURE_MAG_FILTER: u32 = 0x2800;
const GL_TEXTURE_WRAP_S: u32 = 0x2802;
const GL_TEXTURE_WRAP_T: u32 = 0x2803;
const GL_LINEAR: i32 = 0x2601;
const GL_CLAMP_TO_EDGE: i32 = 0x812F;
const GL_RGBA: u32 = 0x1908;
const GL_ALPHA: u32 = 0x1906;
const GL_UNPACK_ALIGNMENT: u32 = 0x0CF5;

unsafe fn load_sym<T>(lib: *mut c_void, name: &CStr) -> Result<T, String> {
    let ptr = unsafe { libc::dlsym(lib, name.as_ptr()) };
    if ptr.is_null() {
        return Err(format!("Missing symbol {}", name.to_string_lossy()));
    }
    Ok(unsafe { std::mem::transmute_copy::<*mut c_void, T>(&ptr) })
}

struct WlEglApi {
    _lib: *mut c_void,
    create: unsafe extern "C" fn(*mut c_void, c_int, c_int) -> *mut c_void,
    resize: unsafe extern "C" fn(*mut c_void, c_int, c_int, c_int, c_int),
    destroy: unsafe extern "C" fn(*mut c_void),
}

impl WlEglApi {
    fn load() -> Result<Self, String> {
        let lib = unsafe { libc::dlopen(c"libwayland-egl.so.1".as_ptr(), libc::RTLD_LAZY | libc::RTLD_LOCAL) };
        if lib.is_null() {
            return Err("libwayland-egl.so.1 not found".to_string());
        }
        unsafe {
            Ok(Self {
                _lib: lib,
                create: load_sym(lib, c"wl_egl_window_create")?,
                resize: load_sym(lib, c"wl_egl_window_resize")?,
                destroy: load_sym(lib, c"wl_egl_window_destroy")?,
            })
        }
    }
}

struct EglApi {
    _lib: *mut c_void,
    get_display: unsafe extern "C" fn(*mut c_void) -> *mut c_void,
    initialize: unsafe extern "C" fn(*mut c_void, *mut i32, *mut i32) -> u32,
    bind_api: unsafe extern "C" fn(u32) -> u32,
    choose_config: unsafe extern "C" fn(*mut c_void, *const i32, *mut *mut c_void, i32, *mut i32) -> u32,
    create_context: unsafe extern "C" fn(*mut c_void, *mut c_void, *mut c_void, *const i32) -> *mut c_void,
    create_window_surface: unsafe extern "C" fn(*mut c_void, *mut c_void, *mut c_void, *const i32) -> *mut c_void,
    make_current: unsafe extern "C" fn(*mut c_void, *mut c_void, *mut c_void, *mut c_void) -> u32,
    swap_interval: unsafe extern "C" fn(*mut c_void, i32) -> u32,
    swap_buffers: unsafe extern "C" fn(*mut c_void, *mut c_void) -> u32,
    destroy_surface: unsafe extern "C" fn(*mut c_void, *mut c_void) -> u32,
    destroy_context: unsafe extern "C" fn(*mut c_void, *mut c_void) -> u32,
    terminate: unsafe extern "C" fn(*mut c_void) -> u32,
}

impl EglApi {
    fn load() -> Result<Self, String> {
        let lib = unsafe { libc::dlopen(c"libEGL.so.1".as_ptr(), libc::RTLD_LAZY | libc::RTLD_LOCAL) };
        if lib.is_null() {
            return Err("libEGL.so.1 not found".to_string());
        }
        unsafe {
            Ok(Self {
                _lib: lib,
                get_display: load_sym(lib, c"eglGetDisplay")?,
                initialize: load_sym(lib, c"eglInitialize")?,
                bind_api: load_sym(lib, c"eglBindAPI")?,
                choose_config: load_sym(lib, c"eglChooseConfig")?,
                create_context: load_sym(lib, c"eglCreateContext")?,
                create_window_surface: load_sym(lib, c"eglCreateWindowSurface")?,
                make_current: load_sym(lib, c"eglMakeCurrent")?,
                swap_interval: load_sym(lib, c"eglSwapInterval")?,
                swap_buffers: load_sym(lib, c"eglSwapBuffers")?,
                destroy_surface: load_sym(lib, c"eglDestroySurface")?,
                destroy_context: load_sym(lib, c"eglDestroyContext")?,
                terminate: load_sym(lib, c"eglTerminate")?,
            })
        }
    }
}

struct GlApi {
    _lib: *mut c_void,
    viewport: unsafe extern "C" fn(i32, i32, i32, i32),
    clear_color: unsafe extern "C" fn(f32, f32, f32, f32),
    clear: unsafe extern "C" fn(u32),
    enable: unsafe extern "C" fn(u32),
    disable: unsafe extern "C" fn(u32),
    blend_func: unsafe extern "C" fn(u32, u32),
    scissor: unsafe extern "C" fn(i32, i32, i32, i32),
    create_shader: unsafe extern "C" fn(u32) -> u32,
    shader_source: unsafe extern "C" fn(u32, i32, *const *const c_char, *const i32),
    compile_shader: unsafe extern "C" fn(u32),
    get_shaderiv: unsafe extern "C" fn(u32, u32, *mut i32),
    delete_shader: unsafe extern "C" fn(u32),
    create_program: unsafe extern "C" fn() -> u32,
    attach_shader: unsafe extern "C" fn(u32, u32),
    bind_attrib_location: unsafe extern "C" fn(u32, u32, *const c_char),
    link_program: unsafe extern "C" fn(u32),
    get_programiv: unsafe extern "C" fn(u32, u32, *mut i32),
    delete_program: unsafe extern "C" fn(u32),
    use_program: unsafe extern "C" fn(u32),
    get_uniform_location: unsafe extern "C" fn(u32, *const c_char) -> i32,
    uniform1f: unsafe extern "C" fn(i32, f32),
    uniform1i: unsafe extern "C" fn(i32, i32),
    uniform2f: unsafe extern "C" fn(i32, f32, f32),
    uniform4f: unsafe extern "C" fn(i32, f32, f32, f32, f32),
    gen_buffers: unsafe extern "C" fn(i32, *mut u32),
    bind_buffer: unsafe extern "C" fn(u32, u32),
    buffer_data: unsafe extern "C" fn(u32, isize, *const c_void, u32),
    buffer_sub_data: unsafe extern "C" fn(u32, isize, isize, *const c_void),
    delete_buffers: unsafe extern "C" fn(i32, *const u32),
    enable_vertex_attrib_array: unsafe extern "C" fn(u32),
    disable_vertex_attrib_array: unsafe extern "C" fn(u32),
    vertex_attrib_pointer: unsafe extern "C" fn(u32, i32, u32, u8, i32, *const c_void),
    draw_arrays: unsafe extern "C" fn(u32, i32, i32),
    gen_textures: unsafe extern "C" fn(i32, *mut u32),
    bind_texture: unsafe extern "C" fn(u32, u32),
    tex_image_2d: unsafe extern "C" fn(u32, i32, i32, i32, i32, i32, u32, u32, *const c_void),
    tex_sub_image_2d: unsafe extern "C" fn(u32, i32, i32, i32, i32, i32, u32, u32, *const c_void),
    tex_parameteri: unsafe extern "C" fn(u32, u32, i32),
    active_texture: unsafe extern "C" fn(u32),
    delete_textures: unsafe extern "C" fn(i32, *const u32),
    pixel_storei: unsafe extern "C" fn(u32, i32),
}

impl GlApi {
    fn load() -> Result<Self, String> {
        let lib = unsafe { libc::dlopen(c"libGLESv2.so.2".as_ptr(), libc::RTLD_LAZY | libc::RTLD_LOCAL) };
        if lib.is_null() {
            return Err("libGLESv2.so.2 not found".to_string());
        }
        unsafe {
            Ok(Self {
                _lib: lib,
                viewport: load_sym(lib, c"glViewport")?,
                clear_color: load_sym(lib, c"glClearColor")?,
                clear: load_sym(lib, c"glClear")?,
                enable: load_sym(lib, c"glEnable")?,
                disable: load_sym(lib, c"glDisable")?,
                blend_func: load_sym(lib, c"glBlendFunc")?,
                scissor: load_sym(lib, c"glScissor")?,
                create_shader: load_sym(lib, c"glCreateShader")?,
                shader_source: load_sym(lib, c"glShaderSource")?,
                compile_shader: load_sym(lib, c"glCompileShader")?,
                get_shaderiv: load_sym(lib, c"glGetShaderiv")?,
                delete_shader: load_sym(lib, c"glDeleteShader")?,
                create_program: load_sym(lib, c"glCreateProgram")?,
                attach_shader: load_sym(lib, c"glAttachShader")?,
                bind_attrib_location: load_sym(lib, c"glBindAttribLocation")?,
                link_program: load_sym(lib, c"glLinkProgram")?,
                get_programiv: load_sym(lib, c"glGetProgramiv")?,
                delete_program: load_sym(lib, c"glDeleteProgram")?,
                use_program: load_sym(lib, c"glUseProgram")?,
                get_uniform_location: load_sym(lib, c"glGetUniformLocation")?,
                uniform1f: load_sym(lib, c"glUniform1f")?,
                uniform1i: load_sym(lib, c"glUniform1i")?,
                uniform2f: load_sym(lib, c"glUniform2f")?,
                uniform4f: load_sym(lib, c"glUniform4f")?,
                gen_buffers: load_sym(lib, c"glGenBuffers")?,
                bind_buffer: load_sym(lib, c"glBindBuffer")?,
                buffer_data: load_sym(lib, c"glBufferData")?,
                buffer_sub_data: load_sym(lib, c"glBufferSubData")?,
                delete_buffers: load_sym(lib, c"glDeleteBuffers")?,
                enable_vertex_attrib_array: load_sym(lib, c"glEnableVertexAttribArray")?,
                disable_vertex_attrib_array: load_sym(lib, c"glDisableVertexAttribArray")?,
                vertex_attrib_pointer: load_sym(lib, c"glVertexAttribPointer")?,
                draw_arrays: load_sym(lib, c"glDrawArrays")?,
                gen_textures: load_sym(lib, c"glGenTextures")?,
                bind_texture: load_sym(lib, c"glBindTexture")?,
                tex_image_2d: load_sym(lib, c"glTexImage2D")?,
                tex_sub_image_2d: load_sym(lib, c"glTexSubImage2D")?,
                tex_parameteri: load_sym(lib, c"glTexParameteri")?,
                active_texture: load_sym(lib, c"glActiveTexture")?,
                delete_textures: load_sym(lib, c"glDeleteTextures")?,
                pixel_storei: load_sym(lib, c"glPixelStorei")?,
            })
        }
    }
}

// ---- Shaders (GLES 2.0 #version 100) ----

const QUAD_VERT: &str = r#"#version 100
attribute vec2 a_pos;
attribute vec2 a_uv;
uniform vec2 u_res;
varying vec2 v_uv;
void main() {
    vec2 ndc = vec2(a_pos.x / u_res.x * 2.0 - 1.0, 1.0 - a_pos.y / u_res.y * 2.0);
    gl_Position = vec4(ndc, 0.0, 1.0);
    v_uv = a_uv;
}
"#;

const SDF_FRAG: &str = r#"#version 100
precision highp float;
varying vec2 v_uv;
uniform vec2 u_half;
uniform vec4 u_radii;
uniform vec4 u_fill;
uniform float u_stroke;
uniform vec4 u_stroke_col;
void main() {
    float r = (v_uv.x < 0.0)
        ? ((v_uv.y < 0.0) ? u_radii.x : u_radii.w)
        : ((v_uv.y < 0.0) ? u_radii.y : u_radii.z);
    vec2 q = abs(v_uv) - (u_half - vec2(r));
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    vec4 out_col = vec4(0.0);
    if (u_fill.a > 0.0) {
        float fa = clamp(0.5 - d, 0.0, 1.0) * u_fill.a;
        out_col = vec4(u_fill.rgb * fa, fa);
    }
    if (u_stroke > 0.0 && u_stroke_col.a > 0.0) {
        float sd = abs(d + u_stroke * 0.5) - u_stroke * 0.5;
        float sa = clamp(0.5 - sd, 0.0, 1.0) * u_stroke_col.a;
        vec4 sc = vec4(u_stroke_col.rgb * sa, sa);
        out_col = sc + out_col * (1.0 - sa);
    }
    gl_FragColor = out_col;
}
"#;

const GLOW_FRAG: &str = r#"#version 100
precision highp float;
varying vec2 v_uv;
uniform vec2 u_res;
uniform float u_reveal;
uniform float u_time;
uniform vec4 u_color;
void main() {
    float aspect = u_res.x / max(u_res.y, 1.0);
    float ease_rev = 1.0 - pow(1.0 - clamp(u_reveal, 0.0, 1.0), 2.6);
    float spread = mix(0.42, 1.0, ease_rev);
    vec2 drift = vec2(cos(u_time * 0.85) * 0.014 + 0.010, sin(u_time * 0.7) * 0.010 - 0.015);
    vec2 p = v_uv - vec2(0.5) - drift;
    p.x *= aspect;
    vec2 q = p / vec2(0.56 * spread, 0.46 * spread);
    float d2 = dot(q, q);
    float outer = exp(-d2 * 3.4) * 0.095;
    float inner = exp(-d2 * 15.0) * 0.075;
    float a = clamp((outer + inner) * ease_rev, 0.0, 0.65);
    vec3 col = mix(vec3(0.84, 0.87, 0.92), u_color.rgb, 0.55);
    gl_FragColor = vec4(col * a, a);
}
"#;

const ARC_FRAG: &str = r#"#version 100
precision highp float;
varying vec2 v_uv;
uniform float u_radius;
uniform float u_width;
uniform float u_progress;
uniform vec4 u_color;
void main() {
    float half_w = u_width * 0.5;
    float r = length(v_uv);
    float d_ring = abs(r - u_radius) - half_w;
    float sweep = 6.2831853 * clamp(u_progress, 0.0, 1.0);
    float d;
    if (u_progress >= 0.999) {
        d = d_ring;
    } else {
        // Angle clockwise from top (-y axis)
        float ang = atan(v_uv.x, -v_uv.y);
        if (ang < 0.0) ang += 6.2831853;
        if (ang <= sweep) {
            d = d_ring;
        } else {
            vec2 p0 = vec2(0.0, -u_radius);
            vec2 p1 = vec2(sin(sweep) * u_radius, -cos(sweep) * u_radius);
            d = min(length(v_uv - p0), length(v_uv - p1)) - half_w;
        }
    }
    float a = clamp(0.5 - d, 0.0, 1.0) * u_color.a;
    gl_FragColor = vec4(u_color.rgb * a, a);
}
"#;

const TEX_FRAG: &str = r#"#version 100
precision mediump float;
varying vec2 v_uv;
uniform sampler2D u_tex;
uniform vec4 u_color;
uniform float u_mode;
void main() {
    vec4 s = texture2D(u_tex, v_uv);
    if (u_mode > 0.5) {
        float a = s.a * u_color.a;
        gl_FragColor = vec4(u_color.rgb * a, a);
    } else {
        gl_FragColor = s * u_color.a;
    }
}
"#;

fn compile_program(gl: &GlApi, vert_src: &str, frag_src: &str) -> Result<u32, String> {
    unsafe {
        let compile = |kind: u32, src: &str| -> Result<u32, String> {
            let sh = (gl.create_shader)(kind);
            let ptr = src.as_ptr() as *const c_char;
            let len = src.len() as i32;
            (gl.shader_source)(sh, 1, &ptr, &len);
            (gl.compile_shader)(sh);
            let mut ok = 0i32;
            (gl.get_shaderiv)(sh, GL_COMPILE_STATUS, &mut ok);
            if ok == 0 {
                (gl.delete_shader)(sh);
                return Err("GLSL shader compile failed".to_string());
            }
            Ok(sh)
        };
        let vs = compile(GL_VERTEX_SHADER, vert_src)?;
        let fs = match compile(GL_FRAGMENT_SHADER, frag_src) {
            Ok(s) => s,
            Err(e) => {
                (gl.delete_shader)(vs);
                return Err(e);
            }
        };
        let prog = (gl.create_program)();
        (gl.attach_shader)(prog, vs);
        (gl.attach_shader)(prog, fs);
        (gl.bind_attrib_location)(prog, 0, c"a_pos".as_ptr());
        (gl.bind_attrib_location)(prog, 1, c"a_uv".as_ptr());
        (gl.link_program)(prog);
        (gl.delete_shader)(vs);
        (gl.delete_shader)(fs);
        let mut ok = 0i32;
        (gl.get_programiv)(prog, GL_LINK_STATUS, &mut ok);
        if ok == 0 {
            (gl.delete_program)(prog);
            return Err("GLSL program link failed".to_string());
        }
        Ok(prog)
    }
}

struct AtlasEntry {
    u0: f32,
    v0: f32,
    u1: f32,
    v1: f32,
}

struct GlyphAtlas {
    tex: u32,
    size: u32,
    pen_x: u32,
    pen_y: u32,
    row_h: u32,
    entries: HashMap<GlyphKey, AtlasEntry>,
    scratch: Vec<u8>,
}

impl GlyphAtlas {
    fn new(gl: &GlApi, size: u32) -> Self {
        let mut tex = 0u32;
        unsafe {
            (gl.gen_textures)(1, &mut tex);
            (gl.bind_texture)(GL_TEXTURE_2D, tex);
            (gl.pixel_storei)(GL_UNPACK_ALIGNMENT, 1);
            (gl.tex_parameteri)(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
            (gl.tex_parameteri)(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            (gl.tex_parameteri)(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            (gl.tex_parameteri)(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
            let zeros = vec![0u8; (size * size) as usize];
            (gl.tex_image_2d)(
                GL_TEXTURE_2D,
                0,
                GL_ALPHA as i32,
                size as i32,
                size as i32,
                0,
                GL_ALPHA,
                GL_UNSIGNED_BYTE,
                zeros.as_ptr() as *const c_void,
            );
        }
        Self {
            tex,
            size,
            pen_x: 1,
            pen_y: 1,
            row_h: 0,
            entries: HashMap::with_capacity(512),
            scratch: Vec::with_capacity(2048),
        }
    }

    fn clear(&mut self, gl: &GlApi) {
        self.entries.clear();
        self.pen_x = 1;
        self.pen_y = 1;
        self.row_h = 0;
        let zeros = vec![0u8; (self.size * self.size) as usize];
        unsafe {
            (gl.bind_texture)(GL_TEXTURE_2D, self.tex);
            (gl.pixel_storei)(GL_UNPACK_ALIGNMENT, 1);
            (gl.tex_sub_image_2d)(
                GL_TEXTURE_2D,
                0,
                0,
                0,
                self.size as i32,
                self.size as i32,
                GL_ALPHA,
                GL_UNSIGNED_BYTE,
                zeros.as_ptr() as *const c_void,
            );
        }
    }

    fn get_or_insert(
        &mut self,
        gl: &GlApi,
        key: GlyphKey,
        gw: u32,
        gh: u32,
        raw_cov: &[u8],
        gamma_fn: impl Fn(u8) -> u8,
    ) -> Option<&AtlasEntry> {
        if !self.entries.contains_key(&key) {
            if gw + 2 > self.size || gh + 2 > self.size {
                return None;
            }
            if self.pen_x + gw + 1 >= self.size {
                self.pen_x = 1;
                self.pen_y += self.row_h + 1;
                self.row_h = 0;
            }
            if self.pen_y + gh + 1 >= self.size {
                self.clear(gl);
            }
            let ax = self.pen_x;
            let ay = self.pen_y;
            self.pen_x += gw + 1;
            self.row_h = self.row_h.max(gh);

            self.scratch.clear();
            self.scratch.extend(raw_cov.iter().map(|&c| gamma_fn(c)));
            unsafe {
                (gl.bind_texture)(GL_TEXTURE_2D, self.tex);
                (gl.pixel_storei)(GL_UNPACK_ALIGNMENT, 1);
                (gl.tex_sub_image_2d)(
                    GL_TEXTURE_2D,
                    0,
                    ax as i32,
                    ay as i32,
                    gw as i32,
                    gh as i32,
                    GL_ALPHA,
                    GL_UNSIGNED_BYTE,
                    self.scratch.as_ptr() as *const c_void,
                );
            }
            let inv = 1.0 / self.size as f32;
            self.entries.insert(
                key,
                AtlasEntry {
                    u0: ax as f32 * inv,
                    v0: ay as f32 * inv,
                    u1: (ax + gw) as f32 * inv,
                    v1: (ay + gh) as f32 * inv,
                },
            );
        }
        self.entries.get(&key)
    }
}

type IconTexKey = (&'static str, u32, Option<(u8, u8, u8, u8)>);
const MAX_ICON_TEXTURES: usize = 256;

pub struct WaylandGpuRenderer {
    wl_egl: WlEglApi,
    egl: EglApi,
    gl: GlApi,
    egl_dpy: *mut c_void,
    egl_ctx: *mut c_void,
    egl_surf: *mut c_void,
    egl_win: *mut c_void,
    width: u32,
    height: u32,

    vbo: u32,
    vbo_offset: isize,
    sdf_prog: u32,
    sdf_u_res: i32,
    sdf_u_half: i32,
    sdf_u_radii: i32,
    sdf_u_fill: i32,
    sdf_u_stroke: i32,
    sdf_u_stroke_col: i32,

    glow_prog: u32,
    glow_u_res: i32,
    glow_u_reveal: i32,
    glow_u_time: i32,
    glow_u_color: i32,

    arc_prog: u32,
    arc_u_res: i32,
    arc_u_radius: i32,
    arc_u_width: i32,
    arc_u_progress: i32,
    arc_u_color: i32,

    tex_prog: u32,
    tex_u_res: i32,
    tex_u_tex: i32,
    tex_u_color: i32,
    tex_u_mode: i32,

    glyph_atlas: GlyphAtlas,
    icon_textures: HashMap<IconTexKey, u32>,
    text_verts: Vec<f32>,
}

impl WaylandGpuRenderer {
    pub fn new(wl_display_ptr: *mut c_void, wl_surface_ptr: *mut c_void, w: u32, h: u32) -> Result<Self, String> {
        if wl_display_ptr.is_null() || wl_surface_ptr.is_null() {
            return Err("Null Wayland pointers".to_string());
        }
        let wl_egl = WlEglApi::load()?;
        let egl = EglApi::load()?;
        let gl = GlApi::load()?;

        unsafe {
            let egl_dpy = (egl.get_display)(wl_display_ptr);
            if egl_dpy == EGL_NO_DISPLAY {
                return Err("eglGetDisplay failed".to_string());
            }
            let mut major = 0i32;
            let mut minor = 0i32;
            if (egl.initialize)(egl_dpy, &mut major, &mut minor) == 0 {
                return Err("eglInitialize failed".to_string());
            }
            if (egl.bind_api)(EGL_OPENGL_ES_API) == 0 {
                (egl.terminate)(egl_dpy);
                return Err("eglBindAPI(GLES) failed".to_string());
            }

            let cfg_attrs = [
                EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
                EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
                EGL_RED_SIZE, 8,
                EGL_GREEN_SIZE, 8,
                EGL_BLUE_SIZE, 8,
                EGL_ALPHA_SIZE, 8,
                EGL_NONE,
            ];
            let mut cfg: *mut c_void = std::ptr::null_mut();
            let mut num_cfg = 0i32;
            if (egl.choose_config)(egl_dpy, cfg_attrs.as_ptr(), &mut cfg, 1, &mut num_cfg) == 0 || num_cfg < 1 {
                (egl.terminate)(egl_dpy);
                return Err("eglChooseConfig(RGBA8) failed".to_string());
            }

            let ctx_attrs = [EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE];
            let egl_ctx = (egl.create_context)(egl_dpy, cfg, EGL_NO_CONTEXT, ctx_attrs.as_ptr());
            if egl_ctx == EGL_NO_CONTEXT {
                (egl.terminate)(egl_dpy);
                return Err("eglCreateContext(GLES2) failed".to_string());
            }

            let pw = w.max(1);
            let ph = h.max(1);
            let egl_win = (wl_egl.create)(wl_surface_ptr, pw as c_int, ph as c_int);
            if egl_win.is_null() {
                (egl.destroy_context)(egl_dpy, egl_ctx);
                (egl.terminate)(egl_dpy);
                return Err("wl_egl_window_create failed".to_string());
            }

            let egl_surf = (egl.create_window_surface)(egl_dpy, cfg, egl_win, std::ptr::null());
            if egl_surf == EGL_NO_SURFACE {
                (wl_egl.destroy)(egl_win);
                (egl.destroy_context)(egl_dpy, egl_ctx);
                (egl.terminate)(egl_dpy);
                return Err("eglCreateWindowSurface failed".to_string());
            }

            if (egl.make_current)(egl_dpy, egl_surf, egl_surf, egl_ctx) == 0 {
                (egl.destroy_surface)(egl_dpy, egl_surf);
                (wl_egl.destroy)(egl_win);
                (egl.destroy_context)(egl_dpy, egl_ctx);
                (egl.terminate)(egl_dpy);
                return Err("eglMakeCurrent failed".to_string());
            }

            // Use Wayland wl_callback::Done for vsync pacing instead of blocking inside eglSwapBuffers.
            (egl.swap_interval)(egl_dpy, 0);

            let cleanup_egl = || {
                (egl.make_current)(egl_dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
                (egl.destroy_surface)(egl_dpy, egl_surf);
                (wl_egl.destroy)(egl_win);
                (egl.destroy_context)(egl_dpy, egl_ctx);
                (egl.terminate)(egl_dpy);
            };
            let mut compiled = Vec::with_capacity(4);
            for frag in [SDF_FRAG, GLOW_FRAG, ARC_FRAG, TEX_FRAG] {
                match compile_program(&gl, QUAD_VERT, frag) {
                    Ok(p) => compiled.push(p),
                    Err(e) => {
                        for p in compiled {
                            (gl.delete_program)(p);
                        }
                        cleanup_egl();
                        return Err(e);
                    }
                }
            }
            let (sdf_prog, glow_prog, arc_prog, tex_prog) =
                (compiled[0], compiled[1], compiled[2], compiled[3]);

            let mut vbo = 0u32;
            (gl.gen_buffers)(1, &mut vbo);
            (gl.bind_buffer)(GL_ARRAY_BUFFER, vbo);
            (gl.buffer_data)(GL_ARRAY_BUFFER, 262144, std::ptr::null(), GL_DYNAMIC_DRAW);
            (gl.enable)(GL_BLEND);
            (gl.blend_func)(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);

            let glyph_atlas = GlyphAtlas::new(&gl, 1024);

            Ok(Self {
                sdf_u_res: (gl.get_uniform_location)(sdf_prog, c"u_res".as_ptr()),
                sdf_u_half: (gl.get_uniform_location)(sdf_prog, c"u_half".as_ptr()),
                sdf_u_radii: (gl.get_uniform_location)(sdf_prog, c"u_radii".as_ptr()),
                sdf_u_fill: (gl.get_uniform_location)(sdf_prog, c"u_fill".as_ptr()),
                sdf_u_stroke: (gl.get_uniform_location)(sdf_prog, c"u_stroke".as_ptr()),
                sdf_u_stroke_col: (gl.get_uniform_location)(sdf_prog, c"u_stroke_col".as_ptr()),

                glow_u_res: (gl.get_uniform_location)(glow_prog, c"u_res".as_ptr()),
                glow_u_reveal: (gl.get_uniform_location)(glow_prog, c"u_reveal".as_ptr()),
                glow_u_time: (gl.get_uniform_location)(glow_prog, c"u_time".as_ptr()),
                glow_u_color: (gl.get_uniform_location)(glow_prog, c"u_color".as_ptr()),

                arc_u_res: (gl.get_uniform_location)(arc_prog, c"u_res".as_ptr()),
                arc_u_radius: (gl.get_uniform_location)(arc_prog, c"u_radius".as_ptr()),
                arc_u_width: (gl.get_uniform_location)(arc_prog, c"u_width".as_ptr()),
                arc_u_progress: (gl.get_uniform_location)(arc_prog, c"u_progress".as_ptr()),
                arc_u_color: (gl.get_uniform_location)(arc_prog, c"u_color".as_ptr()),

                tex_u_res: (gl.get_uniform_location)(tex_prog, c"u_res".as_ptr()),
                tex_u_tex: (gl.get_uniform_location)(tex_prog, c"u_tex".as_ptr()),
                tex_u_color: (gl.get_uniform_location)(tex_prog, c"u_color".as_ptr()),
                tex_u_mode: (gl.get_uniform_location)(tex_prog, c"u_mode".as_ptr()),

                wl_egl,
                egl,
                gl,
                egl_dpy,
                egl_ctx,
                egl_surf,
                egl_win,
                width: pw,
                height: ph,
                vbo,
                vbo_offset: 0,
                sdf_prog,
                glow_prog,
                arc_prog,
                tex_prog,
                glyph_atlas,
                icon_textures: HashMap::with_capacity(64),
                text_verts: Vec::with_capacity(2048),
            })
        }
    }

    fn apply_scissor(&self, stack: &[(i32, i32, i32, i32)], fb_h: i32) {
        unsafe {
            if let Some(&(x0, y0, x1, y1)) = stack.last() {
                (self.gl.enable)(GL_SCISSOR_TEST);
                let w = (x1 - x0).max(0);
                let h = (y1 - y0).max(0);
                (self.gl.scissor)(x0, fb_h - y1, w, h);
            } else {
                (self.gl.disable)(GL_SCISSOR_TEST);
            }
        }
    }

    fn upload_and_draw_quad(&mut self, verts: &[f32; 16]) {
        let byte_len = std::mem::size_of_val(verts) as isize;
        unsafe {
            (self.gl.bind_buffer)(GL_ARRAY_BUFFER, self.vbo);
            if self.vbo_offset + byte_len > 262144 {
                (self.gl.buffer_data)(GL_ARRAY_BUFFER, 262144, std::ptr::null(), GL_DYNAMIC_DRAW);
                self.vbo_offset = 0;
            }
            let off = self.vbo_offset;
            self.vbo_offset += byte_len;
            (self.gl.buffer_sub_data)(
                GL_ARRAY_BUFFER,
                off,
                byte_len,
                verts.as_ptr() as *const c_void,
            );
            (self.gl.enable_vertex_attrib_array)(0);
            (self.gl.enable_vertex_attrib_array)(1);
            (self.gl.vertex_attrib_pointer)(0, 2, GL_FLOAT, 0, 16, off as *const c_void);
            (self.gl.vertex_attrib_pointer)(1, 2, GL_FLOAT, 0, 16, (off + 8) as *const c_void);
            (self.gl.draw_arrays)(GL_TRIANGLE_STRIP, 0, 4);
        }
    }

    fn get_icon_tex(
        &mut self,
        icons: &mut IconCache,
        name: &'static str,
        cache_px: u32,
        tint: Option<Rgba>,
    ) -> Option<u32> {
        let key: IconTexKey = (
            name,
            cache_px.max(1),
            tint.map(|c| (c.r, c.g, c.b, c.a)),
        );
        if let Some(&tex) = self.icon_textures.get(&key) {
            return Some(tex);
        }
        // Rasterize unrotated and rotate the quad vertices so animations never leak textures.
        let pm = icons.get(name, cache_px, tint, 0.0)?;
        if self.icon_textures.len() >= MAX_ICON_TEXTURES {
            unsafe {
                for &old_tex in self.icon_textures.values() {
                    (self.gl.delete_textures)(1, &old_tex);
                }
            }
            self.icon_textures.clear();
        }
        let mut tex = 0u32;
        unsafe {
            (self.gl.gen_textures)(1, &mut tex);
            (self.gl.bind_texture)(GL_TEXTURE_2D, tex);
            (self.gl.pixel_storei)(GL_UNPACK_ALIGNMENT, 4);
            (self.gl.tex_parameteri)(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
            (self.gl.tex_parameteri)(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            (self.gl.tex_parameteri)(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            (self.gl.tex_parameteri)(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
            (self.gl.tex_image_2d)(
                GL_TEXTURE_2D,
                0,
                GL_RGBA as i32,
                pm.width() as i32,
                pm.height() as i32,
                0,
                GL_RGBA,
                GL_UNSIGNED_BYTE,
                pm.data().as_ptr() as *const c_void,
            );
        }
        self.icon_textures.insert(key, tex);
        Some(tex)
    }

    pub fn render_and_swap(
        &mut self,
        cmds: &[DrawCmd],
        icons: &mut IconCache,
        fonts: &mut FontEngine,
        phys_w: u32,
        phys_h: u32,
        scale: f32,
    ) -> Result<(), String> {
        let pw = phys_w.max(1);
        let ph = phys_h.max(1);
        if pw != self.width || ph != self.height {
            self.width = pw;
            self.height = ph;
            unsafe {
                (self.wl_egl.resize)(self.egl_win, pw as c_int, ph as c_int, 0, 0);
            }
        }

        let fw = pw as f32;
        let fh = ph as f32;
        let mut scissor_stack: Vec<(i32, i32, i32, i32)> = Vec::with_capacity(8);

        unsafe {
            (self.gl.viewport)(0, 0, pw as i32, ph as i32);
            (self.gl.disable)(GL_SCISSOR_TEST);
            (self.gl.enable)(GL_BLEND);
            (self.gl.blend_func)(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
            // Orphan the streaming VBO once per frame so glBufferSubData never stalls in-flight draws.
            (self.gl.bind_buffer)(GL_ARRAY_BUFFER, self.vbo);
            (self.gl.buffer_data)(GL_ARRAY_BUFFER, 262144, std::ptr::null(), GL_DYNAMIC_DRAW);
            self.vbo_offset = 0;
        }

        let rgba_f = |c: Rgba| -> (f32, f32, f32, f32) {
            (
                c.r as f32 / 255.0,
                c.g as f32 / 255.0,
                c.b as f32 / 255.0,
                c.a as f32 / 255.0,
            )
        };

        for cmd in cmds {
            match cmd {
                DrawCmd::Clear(scrim_alpha) => {
                    scissor_stack.clear();
                    unsafe {
                        (self.gl.disable)(GL_SCISSOR_TEST);
                        (self.gl.clear_color)(0.0, 0.0, 0.0, *scrim_alpha as f32 / 255.0);
                        (self.gl.clear)(GL_COLOR_BUFFER_BIT);
                    }
                }
                DrawCmd::PushScissor(r) => {
                    let nx0 = (r.x * scale).floor() as i32;
                    let ny0 = (r.y * scale).floor() as i32;
                    let nx1 = ((r.x + r.w) * scale).ceil() as i32;
                    let ny1 = ((r.y + r.h) * scale).ceil() as i32;
                    let next = if let Some(&(px0, py0, px1, py1)) = scissor_stack.last() {
                        (px0.max(nx0), py0.max(ny0), px1.min(nx1), py1.min(ny1))
                    } else {
                        (nx0.max(0), ny0.max(0), nx1.min(pw as i32), ny1.min(ph as i32))
                    };
                    scissor_stack.push(next);
                    self.apply_scissor(&scissor_stack, ph as i32);
                }
                DrawCmd::PopScissor => {
                    scissor_stack.pop();
                    self.apply_scissor(&scissor_stack, ph as i32);
                }
                DrawCmd::SplashGlow { reveal, time, color } => {
                    let (cr, cg, cb, ca) = rgba_f(*color);
                    unsafe {
                        (self.gl.use_program)(self.glow_prog);
                        (self.gl.uniform2f)(self.glow_u_res, fw, fh);
                        (self.gl.uniform1f)(self.glow_u_reveal, *reveal);
                        (self.gl.uniform1f)(self.glow_u_time, *time);
                        (self.gl.uniform4f)(self.glow_u_color, cr, cg, cb, ca);
                    }
                    let verts = [
                        0.0, 0.0, 0.0, 0.0,
                        fw, 0.0, 1.0, 0.0,
                        0.0, fh, 0.0, 1.0,
                        fw, fh, 1.0, 1.0,
                    ];
                    self.upload_and_draw_quad(&verts);
                }
                DrawCmd::SdfRect {
                    rect,
                    radii,
                    fill,
                    stroke_width,
                    stroke_color,
                } => {
                    let rx = rect.x * scale;
                    let ry = rect.y * scale;
                    let rw = rect.w * scale;
                    let rh = rect.h * scale;
                    let hw = rw * 0.5;
                    let hh = rh * 0.5;
                    let pad = 1.0f32;
                    let (fr, fg, fb, fa) = rgba_f(*fill);
                    let (sr, sg, sb, sa) = rgba_f(*stroke_color);
                    unsafe {
                        (self.gl.use_program)(self.sdf_prog);
                        (self.gl.uniform2f)(self.sdf_u_res, fw, fh);
                        (self.gl.uniform2f)(self.sdf_u_half, hw, hh);
                        (self.gl.uniform4f)(
                            self.sdf_u_radii,
                            radii[0] * scale,
                            radii[1] * scale,
                            radii[2] * scale,
                            radii[3] * scale,
                        );
                        (self.gl.uniform4f)(self.sdf_u_fill, fr, fg, fb, fa);
                        (self.gl.uniform1f)(self.sdf_u_stroke, *stroke_width * scale);
                        (self.gl.uniform4f)(self.sdf_u_stroke_col, sr, sg, sb, sa);
                    }
                    let x0 = rx - pad;
                    let y0 = ry - pad;
                    let x1 = rx + rw + pad;
                    let y1 = ry + rh + pad;
                    let u0 = -hw - pad;
                    let v0 = -hh - pad;
                    let u1 = hw + pad;
                    let v1 = hh + pad;
                    let verts = [
                        x0, y0, u0, v0,
                        x1, y0, u1, v0,
                        x0, y1, u0, v1,
                        x1, y1, u1, v1,
                    ];
                    self.upload_and_draw_quad(&verts);
                }
                DrawCmd::Arc {
                    cx,
                    cy,
                    radius,
                    progress,
                    width,
                    color,
                } => {
                    let pcx = cx * scale;
                    let pcy = cy * scale;
                    let pr = radius * scale;
                    let pw_s = width * scale;
                    let ext = pr + pw_s * 0.5 + 2.0;
                    let (cr, cg, cb, ca) = rgba_f(*color);
                    unsafe {
                        (self.gl.use_program)(self.arc_prog);
                        (self.gl.uniform2f)(self.arc_u_res, fw, fh);
                        (self.gl.uniform1f)(self.arc_u_radius, pr);
                        (self.gl.uniform1f)(self.arc_u_width, pw_s);
                        (self.gl.uniform1f)(self.arc_u_progress, *progress);
                        (self.gl.uniform4f)(self.arc_u_color, cr, cg, cb, ca);
                    }
                    let verts = [
                        pcx - ext, pcy - ext, -ext, -ext,
                        pcx + ext, pcy - ext, ext, -ext,
                        pcx - ext, pcy + ext, -ext, ext,
                        pcx + ext, pcy + ext, ext, ext,
                    ];
                    self.upload_and_draw_quad(&verts);
                }
                DrawCmd::Icon {
                    name,
                    x,
                    y,
                    size,
                    cache_px,
                    tint,
                    rot_deg,
                    opacity,
                } => {
                    if let Some(tex) = self.get_icon_tex(icons, name, *cache_px, *tint) {
                        let px = (x * scale).round();
                        let py = (y * scale).round();
                        let sz = size * scale;
                        unsafe {
                            (self.gl.use_program)(self.tex_prog);
                            (self.gl.uniform2f)(self.tex_u_res, fw, fh);
                            (self.gl.active_texture)(GL_TEXTURE0);
                            (self.gl.bind_texture)(GL_TEXTURE_2D, tex);
                            (self.gl.uniform1i)(self.tex_u_tex, 0);
                            (self.gl.uniform4f)(self.tex_u_color, 1.0, 1.0, 1.0, *opacity);
                            (self.gl.uniform1f)(self.tex_u_mode, 0.0);
                        }
                        let verts = if rot_deg.abs() > 1e-4 {
                            let cx = px + sz * 0.5;
                            let cy = py + sz * 0.5;
                            let h = sz * 0.5;
                            let (sin_a, cos_a) = rot_deg.to_radians().sin_cos();
                            let rot = |dx: f32, dy: f32| {
                                (cx + dx * cos_a - dy * sin_a, cy + dx * sin_a + dy * cos_a)
                            };
                            let (x0, y0) = rot(-h, -h);
                            let (x1, y1) = rot(h, -h);
                            let (x2, y2) = rot(-h, h);
                            let (x3, y3) = rot(h, h);
                            [
                                x0, y0, 0.0, 0.0,
                                x1, y1, 1.0, 0.0,
                                x2, y2, 0.0, 1.0,
                                x3, y3, 1.0, 1.0,
                            ]
                        } else {
                            [
                                px, py, 0.0, 0.0,
                                px + sz, py, 1.0, 0.0,
                                px, py + sz, 0.0, 1.0,
                                px + sz, py + sz, 1.0, 1.0,
                            ]
                        };
                        self.upload_and_draw_quad(&verts);
                    }
                }
                DrawCmd::Text {
                    text,
                    x,
                    y_top,
                    family,
                    weight,
                    logical_px,
                    color,
                } => {
                    self.text_verts.clear();
                    let gl = &self.gl;
                    let atlas = &mut self.glyph_atlas;
                    let text_verts = &mut self.text_verts;
                    // Copy gamma LUT values via closure without overlapping borrows on `fonts`
                    let mut lut = [0u8; 256];
                    for (i, slot) in lut.iter_mut().enumerate() {
                        *slot = fonts.gamma_byte(i as u8);
                    }
                    fonts.layout_glyphs(
                        text,
                        *x * scale,
                        *y_top * scale,
                        *family,
                        *weight,
                        *logical_px * scale,
                        |gkey, dx, dy, gw, gh, cov| {
                            if let Some(ent) = atlas.get_or_insert(gl, gkey, gw, gh, cov, |b| lut[b as usize]) {
                                let x0 = dx as f32;
                                let y0 = dy as f32;
                                let x1 = (dx + gw as i32) as f32;
                                let y1 = (dy + gh as i32) as f32;
                                // Two triangles (6 vertices * 4 floats = 24 floats)
                                text_verts.extend_from_slice(&[
                                    x0, y0, ent.u0, ent.v0,
                                    x1, y0, ent.u1, ent.v0,
                                    x0, y1, ent.u0, ent.v1,
                                    x1, y0, ent.u1, ent.v0,
                                    x1, y1, ent.u1, ent.v1,
                                    x0, y1, ent.u0, ent.v1,
                                ]);
                            }
                        },
                    );
                    if !self.text_verts.is_empty() {
                        let (cr, cg, cb, ca) = rgba_f(*color);
                        unsafe {
                            (self.gl.use_program)(self.tex_prog);
                            (self.gl.uniform2f)(self.tex_u_res, fw, fh);
                            (self.gl.active_texture)(GL_TEXTURE0);
                            (self.gl.bind_texture)(GL_TEXTURE_2D, self.glyph_atlas.tex);
                            (self.gl.uniform1i)(self.tex_u_tex, 0);
                            (self.gl.uniform4f)(self.tex_u_color, cr, cg, cb, ca);
                            (self.gl.uniform1f)(self.tex_u_mode, 1.0);
                            (self.gl.bind_buffer)(GL_ARRAY_BUFFER, self.vbo);
                            let byte_len = (self.text_verts.len() * std::mem::size_of::<f32>()) as isize;
                            let off = if byte_len <= 262144 {
                                if self.vbo_offset + byte_len > 262144 {
                                    (self.gl.buffer_data)(GL_ARRAY_BUFFER, 262144, std::ptr::null(), GL_DYNAMIC_DRAW);
                                    self.vbo_offset = 0;
                                }
                                let o = self.vbo_offset;
                                self.vbo_offset += byte_len;
                                (self.gl.buffer_sub_data)(
                                    GL_ARRAY_BUFFER,
                                    o,
                                    byte_len,
                                    self.text_verts.as_ptr() as *const c_void,
                                );
                                o
                            } else {
                                (self.gl.buffer_data)(
                                    GL_ARRAY_BUFFER,
                                    byte_len,
                                    self.text_verts.as_ptr() as *const c_void,
                                    GL_DYNAMIC_DRAW,
                                );
                                self.vbo_offset = byte_len;
                                0
                            };
                            (self.gl.enable_vertex_attrib_array)(0);
                            (self.gl.enable_vertex_attrib_array)(1);
                            (self.gl.vertex_attrib_pointer)(0, 2, GL_FLOAT, 0, 16, off as *const c_void);
                            (self.gl.vertex_attrib_pointer)(1, 2, GL_FLOAT, 0, 16, (off + 8) as *const c_void);
                            (self.gl.draw_arrays)(GL_TRIANGLES, 0, (self.text_verts.len() / 4) as i32);
                        }
                    }
                }
            }
        }

        unsafe {
            (self.gl.disable_vertex_attrib_array)(0);
            (self.gl.disable_vertex_attrib_array)(1);
            if (self.egl.swap_buffers)(self.egl_dpy, self.egl_surf) == 0 {
                return Err("eglSwapBuffers failed".to_string());
            }
        }
        let _ = c_uint::default();
        Ok(())
    }
}

impl Drop for WaylandGpuRenderer {
    fn drop(&mut self) {
        unsafe {
            (self.gl.delete_buffers)(1, &self.vbo);
            (self.gl.delete_program)(self.sdf_prog);
            (self.gl.delete_program)(self.glow_prog);
            (self.gl.delete_program)(self.arc_prog);
            (self.gl.delete_program)(self.tex_prog);
            (self.gl.delete_textures)(1, &self.glyph_atlas.tex);
            for &tex in self.icon_textures.values() {
                (self.gl.delete_textures)(1, &tex);
            }
            (self.egl.make_current)(self.egl_dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
            (self.egl.destroy_surface)(self.egl_dpy, self.egl_surf);
            (self.wl_egl.destroy)(self.egl_win);
            (self.egl.destroy_context)(self.egl_dpy, self.egl_ctx);
            (self.egl.terminate)(self.egl_dpy);
        }
    }
}
