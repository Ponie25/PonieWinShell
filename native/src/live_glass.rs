//! Glass that bends what is really behind it. Windows films each screen without our own windows; a
//! thread of its own softens and bends that picture where there is glass, on the graphics card, and
//! puts it into a picture as large as the screen. The glass shows its part of that.
//!
//! Our windows are left out of the film, but it still delivers a new frame whenever they change. To
//! paint on every frame would therefore never end: we only do it when the glass has moved or the
//! pixels behind it are others than before.

// Ported from ndhuy05/RustyMacOS 1b5ebe57, vendor/smooth-compose/src/{live,glass}.rs
// and smooth-shapes/src/geom.rs. The original lens.hlsl is compiled verbatim.
// Qt supplies animated bounds and owns the HWNDs. Each monitor shares one
// capture pool, D3D11 stage and swap chain across all its Qt windows.
use std::cell::RefCell;
use std::collections::BTreeMap;

use std::sync::{Arc, Mutex, Weak};
use std::time::{Duration, Instant};
use windows::core::*;
use windows::Foundation::TypedEventHandler;
use windows::Graphics::Capture::*;
use windows::Graphics::DirectX::Direct3D11::IDirect3DDevice;
use windows::Graphics::DirectX::DirectXPixelFormat;
use windows::Win32::Foundation::*;
use windows::Win32::Graphics::Direct3D::Fxc::*;
use windows::Win32::Graphics::Direct3D::*;
use windows::Win32::Graphics::Direct3D11::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::Win32::Graphics::Dxgi::*;
use windows::Win32::Graphics::Gdi::HMONITOR;
use windows::Win32::System::Threading::*;
use windows::Win32::System::WinRT::Direct3D11::*;
use windows::Win32::System::WinRT::Graphics::Capture::*;
use windows::Win32::System::WinRT::*;

const FORMAT: DXGI_FORMAT = DXGI_FORMAT_B8G8R8A8_UNORM;
/// Painted around the glass as well, because the compositor is a frame ahead of us while it grows.
const SPARE: f32 = 32.0;
/// How far the rim bends what is behind it, in points. `lens.hlsl` has this number too.
const REACH: f32 = 78.0;
/// How strong the patch behind writing on the switcher is.
#[cfg(test)]
pub const UNDER: f32 = 0.3;

/// The finished picture of a screen, for `CreateCompositionSurfaceForSwapChain`.
pub struct Picture(pub IDXGISwapChain1);
// Swap chains may be used on any thread.
unsafe impl Send for Picture {}

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Rect {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

pub const fn rect(x: f32, y: f32, w: f32, h: f32) -> Rect {
    Rect { x, y, w, h }
}

impl Rect {
    pub fn right(&self) -> f32 {
        self.x + self.w
    }
    pub fn bottom(&self) -> f32 {
        self.y + self.h
    }
    pub fn inset(&self, dx: f32, dy: f32) -> Rect {
        rect(
            self.x + dx,
            self.y + dy,
            (self.w - 2.0 * dx).max(0.0),
            (self.h - 2.0 * dy).max(0.0),
        )
    }
    pub fn offset(&self, dx: f32, dy: f32) -> Rect {
        rect(self.x + dx, self.y + dy, self.w, self.h)
    }
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Shape {
    pub rect: Rect,
    pub radius: f32,
}

#[derive(Clone, Copy, PartialEq)]
pub(crate) enum Part {
    /// Cut to its shape by the compositor.
    Lens(Look),
    Card(Look),
    Shade(Shade),
}
/// Something to be painted for a piece of glass.
#[derive(Clone, Copy, PartialEq)]
pub(crate) struct Pane {
    pub shape: Shape,
    pub part: Part,
}
fn around(cards: &[(Shape, Look)]) -> Option<Rect> {
    let join = |a: Rect, b: Rect| {
        let (x, y) = (a.x.min(b.x), a.y.min(b.y));
        rect(x, y, a.right().max(b.right()) - x, a.bottom().max(b.bottom()) - y)
    };
    cards.iter().map(|c| c.0.rect).reduce(join)
}

/// The kinds of glass macOS 27 has.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Make {
    /// The Dock.
    Dock,
    /// The app switcher: the same glass, cut out on its own.
    Switcher,
    /// A tile of Control Center.
    Tile,
    Menu,
    /// The same glass, but it stands higher.
    Dialog,
    /// A name above the Dock, with a tip that points at its icon.
    Label,
    Note,
    /// The field of Spotlight, and what is found with it. The writing on both is white in either mode.
    Field,
    Night,
}

/// How a piece of glass treats what is behind it. Lengths are in pixels. Pairs are for its upper and
/// lower edge.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Look {
    pub blur: f32,
    /// Share of the light from behind that gets through.
    pub light: [f32; 2],
    /// How much stronger colours get compared to that.
    pub colour: f32,
    /// Light of its own.
    pub own: [f32; 2],
    /// The line where the edge faces up or down, and the soft glow inside it.
    pub shine: f32,
    pub glow: f32,
    /// The dark line around it: everywhere, and on top of that at the sides.
    pub dark: [f32; 2],
    /// Height of the tip below it.
    pub tail: f32,
    /// Pixels in a point.
    pub unit: f32,
}

impl Make {
    /// The Dock, the switcher and the tiles are fitted to pictures of macOS 27 that show the same place
    /// with and without the glass. The others are clearer than there, as far as writing stays readable.
    /// Colours are weaker than there: a Mac makes them stronger than they are behind the glass.
    /// All that is so with `solid` at 0.5. At 0 glass is as clear as can be, at 1 almost solid.
    pub fn look(self, dark: bool, solid: f32, unit: f32) -> Look {
        let l = Look {
            blur: 4.0 * unit,
            light: [0.73; 2],
            colour: 1.25,
            own: [0.156; 2],
            shine: 0.0,
            glow: 0.05,
            dark: [0.0, 0.0],
            tail: 0.0,
            unit,
        };
        let both = |light: f32, own: f32| ([light; 2], [own; 2]);
        let (light, own) = match (self, dark) {
            (Make::Dock | Make::Switcher, false) => both(0.73, 0.156),
            // There is no such picture of these two in dark mode, so this is a guess.
            (Make::Dock | Make::Switcher, true) => both(0.62, 0.10),
            // The same in both modes.
            (Make::Tile, _) => both(0.61, 0.127),
            (Make::Menu | Make::Dialog | Make::Label | Make::Note, false) => both(0.56, 0.41),
            (Make::Menu | Make::Dialog | Make::Label | Make::Note, true) => both(0.47, 0.07),
            (Make::Field, _) => ([0.42, 0.52], [0.02, 0.05]),
            (Make::Night, _) => ([0.46, 0.52], [0.04, 0.05]),
        };
        let l = Look { light, own, ..l };
        let l = match self {
            Make::Dock => l,
            Make::Switcher => Look {
                blur: 5.0 * unit,
                shine: 0.25,
                dark: [0.0, 0.45],
                ..l
            },
            Make::Tile => Look {
                shine: 0.42,
                glow: 0.148,
                dark: [0.0, 0.45],
                ..l
            },
            Make::Menu | Make::Dialog => Look {
                blur: 6.0 * unit,
                shine: 0.25,
                glow: 0.10,
                dark: [0.1, 0.35],
                ..l
            },
            Make::Label => Look {
                shine: 0.20,
                glow: 0.05,
                dark: [0.1, 0.2],
                tail: 6.2 * unit,
                ..l
            },
            Make::Note | Make::Field | Make::Night => Look {
                blur: 5.0 * unit,
                shine: 0.25,
                glow: 0.10,
                dark: [0.1, 0.35],
                ..l
            },
        };
        let (light, own, blur, colour) = match (self, dark) {
            (Make::Dock, _) if solid < 0.5 => (0.94, 0.01, 0.1, 1.0),
            (Make::Tile, _) if solid < 0.5 => (0.72, 0.015, 0.1, 1.0),
            // Any clearer, and writing could not be read over the worst that may be behind it.
            (Make::Switcher, false) if solid < 0.5 => (0.85, 0.10, 0.5, 1.0),
            (Make::Switcher, true) if solid < 0.5 => (0.74, 0.03, 0.5, 1.0),
            (Make::Field | Make::Night, _) if solid < 0.5 => (0.56, 0.0, 0.5, 1.0),
            (_, false) if solid < 0.5 => (0.61, 0.37, 0.5, 1.0),
            (_, true) if solid < 0.5 => (0.50, 0.03, 0.5, 1.0),
            (Make::Tile, _) => (0.08, 0.17, 1.0, l.colour),
            (Make::Field | Make::Night, _) => (0.08, 0.10, 1.0, l.colour),
            // The Recycle Bin is white.
            (Make::Dock | Make::Switcher, false) => (0.08, 0.70, 1.0, l.colour),
            (_, false) => (0.08, 0.90, 1.0, l.colour),
            (_, true) => (0.08, 0.13, 1.0, l.colour),
        };
        let far = (2.0 * solid - 1.0).abs().min(1.0);
        let to = |from: f32, end: f32| from + (end - from) * far;
        Look {
            light: l.light.map(|v| to(v, light)),
            own: l.own.map(|v| to(v, own)),
            blur: to(l.blur, l.blur * blur),
            colour: to(l.colour, colour),
            ..l
        }
    }
    pub fn shade(self, unit: f32) -> Shade {
        let (blur, black, drop, grow) = match self {
            // Dims everything around the tiles.
            Make::Tile => (48.0, 0.098, 0.0, 41.0),
            Make::Dock | Make::Menu => (9.0, 0.22, 4.0, 0.0),
            Make::Label => (5.0, 0.12, 2.0, 0.0),
            Make::Switcher => (20.0, 0.10, 6.0, 0.0),
            Make::Note => (36.0, 0.25, 4.0, 0.0),
            Make::Dialog | Make::Field | Make::Night => (21.0, 0.38, 21.0, 0.0),
        };
        Shade {
            blur: blur * unit,
            black,
            drop: drop * unit,
            grow: grow * unit,
        }
    }
}

/// The shadow of glass that stands `apart`, in pixels.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Shade {
    pub blur: f32,
    pub black: f32,
    /// How far it lies below what throws it, and how much larger it is on every side.
    pub drop: f32,
    pub grow: f32,
}
impl Shade {
    fn cast(&self, by: Rect) -> Rect {
        by.inset(-self.grow, -self.grow).offset(0.0, self.drop)
    }
    /// As far as anything can be seen of it, and of what throws it.
    pub(crate) fn area(&self, by: Rect) -> Rect {
        self.cast(by).inset(-2.8 * self.blur, -2.8 * self.blur)
    }
}

/// Wakes the thread that paints.
#[derive(Clone, Copy)]
pub(crate) struct Bell(isize);
impl Bell {
    pub(crate) fn ring(self) {
        let _ = unsafe { SetEvent(HANDLE(self.0 as _)) };
    }
}

/// Bounds come from QQuickItem::mapRectToScene on the GUI thread, in physical
/// monitor pixels. Never dereference a Qt object on the capture thread.
struct Scene {
    monitor: isize,
    windows: Mutex<BTreeMap<usize, Vec<Pane>>>,
    picture: Mutex<Option<Picture>>,
    changed: extern "C" fn(),
    bell: Bell,
}

impl Scene {
    fn panes(&self) -> Vec<Pane> {
        self.windows.lock().unwrap().values().flatten().copied().collect()
    }
    fn tell(&self, picture: Option<Picture>) {
        *self.picture.lock().unwrap() = picture;
        (self.changed)();
    }
}

struct Live {
    scenes: Arc<Mutex<Vec<Weak<Scene>>>>,
    screens: BTreeMap<isize, Arc<Scene>>,
    bell: Bell,
}

impl Live {
    fn start() -> Result<Live> {
        let bell = Bell(unsafe { CreateEventW(None, false, false, None)? }.0 as isize);
        let scenes = Arc::new(Mutex::new(Vec::new()));
        let worker = scenes.clone();
        if std::thread::Builder::new()
            .name("live-glass".into())
            .spawn(move || work(&worker, bell))
            .is_err()
        {
            let _ = unsafe { CloseHandle(HANDLE(bell.0 as _)) };
            return Err(Error::empty());
        }
        Ok(Live {
            scenes,
            bell,
            screens: BTreeMap::new(),
        })
    }
    fn update(&mut self, monitor: isize, host: usize, panes: Vec<Pane>, changed: extern "C" fn()) {
        if panes.is_empty() {
            if let Some(scene) = self.screens.get(&monitor) {
                let mut windows = scene.windows.lock().unwrap();
                windows.remove(&host);
                if windows.is_empty() {
                    drop(windows);
                    self.screens.remove(&monitor);
                }
                self.bell.ring();
            }
            return;
        }
        let scene = self.screens.entry(monitor).or_insert_with(|| {
            let scene = Arc::new(Scene {
                monitor,
                windows: Mutex::default(),
                picture: Mutex::default(),
                changed,
                bell: self.bell,
            });
            let mut all = self.scenes.lock().unwrap();
            all.retain(|s| s.strong_count() > 0);
            all.push(Arc::downgrade(&scene));
            scene
        });
        let mut windows = scene.windows.lock().unwrap();
        if windows.get(&host) != Some(&panes) {
            windows.insert(host, panes);
            scene.bell.ring();
        }
    }
}

// Matches LiveTile in glass_host.h. Role order follows Make above.
#[repr(C)]
struct LiveTile {
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    radius: f32,
    unit: f32,
    solid: f32,
    role: u32,
    dark: u32,
}

fn panels(tiles: &[LiveTile]) -> Vec<Pane> {
    use Make::*;
    let mut cards = Vec::new();
    let mut shade = None;
    let mut lenses = Vec::new();
    for t in tiles {
        if t.w < 1.0 || t.h < 1.0 || t.unit <= 0.0 {
            continue;
        }
        let make = match t.role {
            0 => Dock,
            1 => Switcher,
            2 => Tile,
            4 => Dialog,
            5 => Label,
            6 => Note,
            7 => Field,
            8 => Night,
            _ => Menu,
        };
        let shape = Shape {
            rect: rect(t.x, t.y, t.w, t.h),
            radius: t.radius,
        };
        let mut look = make.look(t.dark != 0, t.solid, t.unit);
        // RustyMacOS keeps these roles dark in both appearances. Golden Gate
        // uses its light Menu transfer with the original rim, blur and shadow.
        if t.dark == 0 && matches!(make, Tile | Field | Night) {
            let light = Menu.look(false, t.solid, t.unit);
            look.light = light.light;
            look.own = light.own;
        }
        if make == Dock {
            lenses.push(Pane {
                shape,
                part: Part::Lens(look),
            });
        } else {
            shade.get_or_insert(make.shade(t.unit));
            cards.push((shape, look));
        }
    }
    // RustyMacOS glass::Body::seen casts one shade around a group of cards.
    if let (Some(s), Some(all)) = (shade, around(&cards)) {
        lenses.push(Pane {
            shape: Shape { rect: all, radius: 0.0 },
            part: Part::Shade(s),
        });
        lenses.extend(cards.into_iter().map(|(shape, look)| Pane {
            shape,
            part: Part::Card(look),
        }));
    }
    lenses
}

thread_local! {
    static LIVE: RefCell<Option<Live>> = const { RefCell::new(None) };
}

// Called only by Qt's GUI thread. The slice is borrowed for this call only.
// Transfer one COM reference to the caller, even when it reuses a surface.
#[no_mangle]
unsafe extern "C" fn ponie_live_tiles(
    monitor: isize,
    host: usize,
    tiles: *const LiveTile,
    count: usize,
    changed: extern "C" fn(),
    shade: *mut Rect,
) -> *mut std::ffi::c_void {
    LIVE.with_borrow_mut(|state| {
        let none = std::ptr::null_mut();
        let panes = if count == 0 {
            vec![]
        } else {
            panels(std::slice::from_raw_parts(tiles, count))
        };
        if state.is_none() && !panes.is_empty() {
            *state = Live::start().ok();
        }
        let Some(live) = state else { return none };
        if !shade.is_null() {
            if let Some(p) = panes.iter().find(|p| matches!(p.part, Part::Shade(_))) {
                *shade = p.area();
            }
        }
        live.update(monitor, host, panes, changed);
        if count == 0 {
            return none;
        }
        let Some(s) = live.screens.get(&monitor) else {
            return none;
        };
        let picture = s.picture.lock().unwrap();
        picture.as_ref().map_or(none, |p| p.0.clone().into_raw())
    })
}

fn work(scenes: &Mutex<Vec<Weak<Scene>>>, bell: Bell) {
    unsafe {
        let _ = RoInitialize(RO_INIT_MULTITHREADED);
    }
    let mut card: Option<Card> = None;
    let mut stages: Vec<Stage> = vec![];
    let (mut fails, mut again) = (0, Instant::now());
    loop {
        // Frames wake us, but a lost graphics card sends none.
        let wait = match (stages.is_empty(), fails) {
            (false, _) => 2000,
            (true, 0) => INFINITE,
            _ => again.saturating_duration_since(Instant::now()).as_millis() as u32 + 1,
        };
        unsafe {
            WaitForSingleObject(HANDLE(bell.0 as _), wait);
        }
        let want: Vec<Arc<Scene>> = scenes
            .lock()
            .unwrap()
            .iter()
            .filter_map(Weak::upgrade)
            .filter(|s| !s.windows.lock().unwrap().is_empty())
            .collect();
        stages.retain(|g| want.iter().any(|w| g.scene.ptr_eq(&Arc::downgrade(w))));
        if want.is_empty() {
            if card.take().is_some() {
                crate::config::diagnostic("Live Glass released");
            }
            fails = 0;
            continue;
        }
        if fails > 0 && Instant::now() < again {
            continue;
        }
        let done = (|| -> Result<bool> {
            let card = match &mut card {
                Some(c) => c,
                none => none.insert(Card::new()?),
            };
            unsafe { card.device.GetDeviceRemovedReason()? };
            let mut painted = false;
            for w in &want {
                let i = match stages.iter().position(|g| g.scene.ptr_eq(&Arc::downgrade(w))) {
                    Some(i) => i,
                    None => {
                        stages.push(Stage::new(card, w)?);
                        stages.len() - 1
                    }
                };
                if stages[i].step(card, w)? {
                    painted = true;
                    if !std::mem::replace(&mut stages[i].told, true) {
                        w.tell(Some(Picture(stages[i].swap.clone())));
                        crate::config::diagnostic("Live Glass first DXGI frame");
                    }
                }
            }
            Ok(painted)
        })();
        match done {
            Ok(true) => fails = 0,
            Ok(false) => {}
            // The graphics card may be gone for a moment, or this Windows may not let us film at all.
            Err(error) => {
                crate::config::diagnostic(&format!("Live Glass unavailable HRESULT={:?}", error.code()));
                stages.clear();
                for scene in &want {
                    scene.tell(None);
                }
                card = None;
                again = Instant::now() + Duration::from_secs(1 << fails.min(9));
                fails += 1;
            }
        }
    }
}

/// As `Numbers` in the shaders.
#[repr(C)]
#[derive(Clone, Copy, Default)]
struct Numbers {
    area: [f32; 4],
    glass: [f32; 4],
    size: [f32; 2],
    radius: f32,
    power: f32,
    light: [f32; 2],
    own: [f32; 2],
    dark: [f32; 2],
    shine: f32,
    glow: f32,
    colour: f32,
    blur: f32,
    tail: f32,
    unit: f32,
}

struct Card {
    device: ID3D11Device,
    context: ID3D11DeviceContext,
    /// Windows copies frames with the same context, on a thread of its own.
    turns: ID3D11Multithread,
    film: IDirect3DDevice,
    factory: IDXGIFactory2,
    numbers: ID3D11Buffer,
    corner: ID3D11VertexShader,
    differ: ID3D11PixelShader,
    lens: ID3D11PixelShader,
    card: ID3D11PixelShader,
    shade: ID3D11PixelShader,
    /// Shadows and soft edges lie on what is there already.
    over: ID3D11BlendState,
    smooth: ID3D11SamplerState,
    count: ID3D11Query,
}

fn compile(name: PCSTR, kind: PCSTR) -> Result<Vec<u8>> {
    const TEXT: &str = include_str!("lens.hlsl");
    unsafe {
        let mut code = None;
        D3DCompile(
            TEXT.as_ptr() as _,
            TEXT.len(),
            None,
            None,
            None,
            name,
            kind,
            D3DCOMPILE_OPTIMIZATION_LEVEL3,
            0,
            &mut code,
            None,
        )?;
        let code = code.ok_or(Error::empty())?;
        Ok(std::slice::from_raw_parts(code.GetBufferPointer() as *const u8, code.GetBufferSize()).to_vec())
    }
}
/// What a call was to fill in.
fn made<T>(f: impl FnOnce(*mut Option<T>) -> Result<()>) -> Result<T> {
    let mut slot = None;
    f(&mut slot)?;
    slot.ok_or(Error::empty())
}

impl Card {
    fn new() -> Result<Card> {
        unsafe {
            let mut context = None;
            let device: ID3D11Device = made(|d| {
                D3D11CreateDevice(
                    None,
                    D3D_DRIVER_TYPE_HARDWARE,
                    HMODULE::default(),
                    D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                    None,
                    D3D11_SDK_VERSION,
                    Some(d),
                    None,
                    Some(&mut context),
                )
            })?;
            let dxgi: IDXGIDevice1 = device.cast()?;
            let adapter: IDXGIAdapter1 = dxgi.GetAdapter()?.cast()?;
            if adapter.GetDesc1()?.Flags & DXGI_ADAPTER_FLAG_SOFTWARE.0 as u32 != 0 {
                return Err(DXGI_ERROR_UNSUPPORTED.into());
            }
            let turns: ID3D11Multithread = device.cast()?;
            let _ = turns.SetMultithreadProtected(true);
            let buffer = D3D11_BUFFER_DESC {
                ByteWidth: size_of::<Numbers>() as u32,
                Usage: D3D11_USAGE_DEFAULT,
                BindFlags: D3D11_BIND_CONSTANT_BUFFER.0 as u32,
                ..Default::default()
            };
            let sampler = D3D11_SAMPLER_DESC {
                Filter: D3D11_FILTER_MIN_MAG_MIP_LINEAR,
                AddressU: D3D11_TEXTURE_ADDRESS_MIRROR,
                AddressV: D3D11_TEXTURE_ADDRESS_MIRROR,
                AddressW: D3D11_TEXTURE_ADDRESS_MIRROR,
                MaxLOD: f32::MAX,
                ..Default::default()
            };
            let mut over = D3D11_BLEND_DESC::default();
            over.RenderTarget[0] = D3D11_RENDER_TARGET_BLEND_DESC {
                BlendEnable: true.into(),
                SrcBlend: D3D11_BLEND_ONE,
                DestBlend: D3D11_BLEND_INV_SRC_ALPHA,
                BlendOp: D3D11_BLEND_OP_ADD,
                SrcBlendAlpha: D3D11_BLEND_ONE,
                DestBlendAlpha: D3D11_BLEND_INV_SRC_ALPHA,
                BlendOpAlpha: D3D11_BLEND_OP_ADD,
                RenderTargetWriteMask: D3D11_COLOR_WRITE_ENABLE_ALL.0 as u8,
            };
            let pixels = |name| -> Result<ID3D11PixelShader> {
                made(|s| device.CreatePixelShader(&compile(name, s!("ps_4_0"))?, None, Some(s)))
            };
            Ok(Card {
                film: CreateDirect3D11DeviceFromDXGIDevice(&dxgi)?.cast()?,
                factory: adapter.GetParent()?,
                numbers: made(|b| device.CreateBuffer(&buffer, None, Some(b)))?,
                corner: made(|s| device.CreateVertexShader(&compile(s!("corner"), s!("vs_4_0"))?, None, Some(s)))?,
                differ: pixels(s!("differ"))?,
                lens: pixels(s!("lens"))?,
                card: pixels(s!("card"))?,
                shade: pixels(s!("shade"))?,
                over: made(|b| device.CreateBlendState(&over, Some(b)))?,
                smooth: made(|s| device.CreateSamplerState(&sampler, Some(s)))?,
                count: made(|q| {
                    device.CreateQuery(
                        &D3D11_QUERY_DESC {
                            Query: D3D11_QUERY_OCCLUSION,
                            MiscFlags: 0,
                        },
                        Some(q),
                    )
                })?,
                context: context.ok_or(Error::empty())?,
                turns,
                device,
            })
        }
    }
    fn draw(
        &self,
        with: &ID3D11PixelShader,
        over: bool,
        from: [Option<ID3D11ShaderResourceView>; 2],
        to: Option<&ID3D11RenderTargetView>,
        n: &Numbers,
    ) {
        let c = &self.context;
        unsafe {
            self.turns.Enter();
            c.UpdateSubresource(&self.numbers, 0, None, n as *const _ as _, 0, 0);
            // First where to: a picture that is still being painted on cannot be read.
            c.PSSetShaderResources(0, Some(&[None, None]));
            c.OMSetRenderTargets(Some(&[to.cloned()]), None);
            c.PSSetShaderResources(0, Some(&from));
            c.PSSetSamplers(0, Some(&[Some(self.smooth.clone())]));
            c.PSSetConstantBuffers(0, Some(&[Some(self.numbers.clone())]));
            c.VSSetConstantBuffers(0, Some(&[Some(self.numbers.clone())]));
            c.IASetPrimitiveTopology(D3D_PRIMITIVE_TOPOLOGY_TRIANGLESTRIP);
            c.VSSetShader(&self.corner, None);
            c.PSSetShader(with, None);
            c.OMSetBlendState(over.then_some(&self.over), None, u32::MAX);
            c.RSSetViewports(Some(&[D3D11_VIEWPORT {
                TopLeftX: 0.0,
                TopLeftY: 0.0,
                Width: n.size[0],
                Height: n.size[1],
                MinDepth: 0.0,
                MaxDepth: 1.0,
            }]));
            c.Draw(4, 0);
            self.turns.Leave();
        }
    }
    fn view(&self, t: &ID3D11Texture2D) -> Result<ID3D11ShaderResourceView> {
        made(|v| unsafe { self.device.CreateShaderResourceView(t, None, Some(v)) })
    }
    fn target(&self, t: &ID3D11Texture2D) -> Result<ID3D11RenderTargetView> {
        made(|v| unsafe { self.device.CreateRenderTargetView(t, None, Some(v)) })
    }
}

/// The screen, and smaller and smaller ones for wider blur.
struct Frame {
    pixels: ID3D11Texture2D,
    view: ID3D11ShaderResourceView,
}

#[derive(Debug, PartialEq)]
enum Need {
    Nothing,
    Compare,
    Paint,
}
impl Pane {
    /// All that is painted for it.
    fn area(&self) -> Rect {
        let r = self.shape.rect;
        match self.part {
            Part::Lens(_) => r.inset(-SPARE, -SPARE),
            Part::Card(l) => {
                let r = r.inset(-l.unit - 1.0, -l.unit - 1.0);
                Rect { h: r.h + l.tail, ..r }
            }
            Part::Shade(s) => s.area(r),
        }
    }
    /// Where it matters what is behind it.
    fn behind(&self) -> Option<Rect> {
        let (least, l) = match self.part {
            Part::Lens(l) => (SPARE, l),
            Part::Card(l) => (0.0, l),
            Part::Shade(_) => return None,
        };
        let r = self.shape.rect;
        // Thin glass shows on one side what is beyond the other.
        let over = |side: f32| ((REACH * l.unit - side).max(0.0) + 2.0 * l.blur).max(least);
        Some(r.inset(-over(r.w), -over(r.h) - l.tail))
    }
    fn numbers(&self, area: Rect, size: [f32; 2]) -> Numbers {
        let s = &self.shape;
        let most = s.rect.w.min(s.rect.h) / 2.0;
        let round = s.radius.min(most);
        let l = match self.part {
            Part::Lens(l) | Part::Card(l) => l,
            Part::Shade(s) => {
                return Numbers {
                    area: array(area),
                    glass: array(s.cast(self.shape.rect)),
                    size,
                    light: [s.black; 2],
                    blur: s.blur,
                    ..Default::default()
                }
            }
        };
        // Apple's corners start to bend earlier than a circle that is as round in its middle.
        let radius = if matches!(self.part, Part::Card(_)) {
            (round * 1.285).min(most)
        } else {
            round
        };
        // A flat Windows bar has square corners. Use the circular distance
        // at zero radius, where the original rounded-corner formula divides by log2(1).
        let power = if round <= 0.0 {
            2.0
        } else {
            -1.0 / (1.0 - 0.2929 * round / radius.max(1.0)).log2()
        };
        let Look {
            blur,
            light,
            colour,
            own,
            shine,
            glow,
            dark,
            tail,
            unit,
        } = l;
        Numbers {
            area: array(area),
            glass: array(s.rect),
            size,
            radius,
            power,
            light,
            own,
            dark,
            shine,
            glow,
            colour,
            blur,
            tail,
            unit,
        }
    }
}
/// What glass in these places asks for. `touched` tells whether something may have changed behind it.
fn need(panes: &[Pane], drawn: &mut Vec<Pane>, touched: bool) -> Need {
    if panes.is_empty() {
        // Nobody looks behind it until it comes back, so it is painted then, even in the same place.
        drawn.clear();
    }
    if panes != &drawn[..] {
        Need::Paint
    } else if touched && !panes.is_empty() {
        Need::Compare
    } else {
        Need::Nothing
    }
}

/// One screen that is being filmed.
struct Stage {
    scene: Weak<Scene>,
    size: [f32; 2],
    pool: Direct3D11CaptureFramePool,
    session: GraphicsCaptureSession,
    /// Frames say where they differ from the one before.
    regions: bool,
    swap: IDXGISwapChain1,
    /// A frame that made no difference to the glass, or not yet.
    next: Option<Direct3D11CaptureFrame>,
    /// The newest frame that did, and the one before it.
    frames: [Frame; 2],
    filmed: bool,
    /// The smaller ones are still those of an older frame.
    fresh: bool,
    drawn: Vec<Pane>,
    /// The shadows in the picture. Where they no longer are, they have to be taken out.
    shades: Vec<Pane>,
    told: bool,
}

fn array(r: Rect) -> [f32; 4] {
    [r.x, r.y, r.w, r.h]
}

fn meets(a: &Rect, b: &Rect) -> bool {
    a.x < b.right() && b.x < a.right() && a.y < b.bottom() && b.y < a.bottom()
}

impl Stage {
    fn new(card: &Card, s: &Arc<Scene>) -> Result<Stage> {
        unsafe {
            let item: GraphicsCaptureItem = factory::<GraphicsCaptureItem, IGraphicsCaptureItemInterop>()?
                .CreateForMonitor(HMONITOR(s.monitor as _))?;
            let size = item.Size()?;
            let (w, h) = (size.Width as u32, size.Height as u32);
            let desc = DXGI_SWAP_CHAIN_DESC1 {
                Width: w,
                Height: h,
                Format: FORMAT,
                SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                BufferUsage: DXGI_USAGE_RENDER_TARGET_OUTPUT,
                BufferCount: 2,
                Scaling: DXGI_SCALING_STRETCH,
                SwapEffect: DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL,
                AlphaMode: DXGI_ALPHA_MODE_PREMULTIPLIED,
                ..Default::default()
            };
            let swap = card.factory.CreateSwapChainForComposition(&card.device, &desc, None)?;
            let frame = || -> Result<Frame> {
                let d = D3D11_TEXTURE2D_DESC {
                    Width: w,
                    Height: h,
                    MipLevels: 6,
                    ArraySize: 1,
                    Format: FORMAT,
                    SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                    BindFlags: (D3D11_BIND_RENDER_TARGET.0 | D3D11_BIND_SHADER_RESOURCE.0) as u32,
                    MiscFlags: D3D11_RESOURCE_MISC_GENERATE_MIPS.0 as u32,
                    ..Default::default()
                };
                let pixels = made(|t| card.device.CreateTexture2D(&d, None, Some(t)))?;
                Ok(Frame {
                    view: card.view(&pixels)?,
                    pixels,
                })
            };
            let frames = [frame()?, frame()?];
            // One of them may be kept as `next`.
            let pool = Direct3D11CaptureFramePool::CreateFreeThreaded(
                &card.film,
                DirectXPixelFormat::B8G8R8A8UIntNormalized,
                3,
                size,
            )?;
            let session = pool.CreateCaptureSession(&item)?;
            let g = Stage {
                scene: Arc::downgrade(s),
                size: [w as f32, h as f32],
                pool,
                session,
                regions: false,
                swap,
                next: None,
                frames,
                filmed: false,
                fresh: false,
                drawn: vec![],
                shades: vec![],
                told: false,
            };
            g.film(s.bell)
        }
    }
    fn film(mut self, bell: Bell) -> Result<Stage> {
        self.pool.FrameArrived(&TypedEventHandler::new(move |_, _| {
            bell.ring();
            Ok(())
        }))?;
        // Better no live glass than a yellow frame around the screen all day.
        let _ = GraphicsCaptureAccess::RequestAccessAsync(GraphicsCaptureAccessKind::Borderless)?.join();
        self.session.SetIsBorderRequired(false)?;
        self.session.SetIsCursorCaptureEnabled(false)?;
        self.regions = self
            .session
            .SetDirtyRegionMode(GraphicsCaptureDirtyRegionMode::ReportOnly)
            .is_ok();
        self.session.StartCapture()?;
        Ok(self)
    }
    /// Get the newest frame. Tells whether something may have changed behind the glass.
    fn take(&mut self, panes: &[Pane]) -> Result<bool> {
        let mut touched = false;
        while let Ok(f) = self.pool.TryGetNextFrame() {
            touched |= !self.regions
                || f.DirtyRegions()?.into_iter().any(|r| {
                    panes
                        .iter()
                        .filter_map(Pane::behind)
                        .any(|p| meets(&p, &rect(r.X as f32, r.Y as f32, r.Width as f32, r.Height as f32)))
                });
            if let Some(old) = self.next.replace(f) {
                old.Close()?;
            }
        }
        Ok(touched)
    }
    fn step(&mut self, card: &Card, scene: &Scene) -> Result<bool> {
        let panes = scene.panes();
        let touched = self.take(&panes)?;
        let need = need(&panes, &mut self.drawn, touched);
        if need == Need::Nothing {
            return Ok(false);
        }
        if let Some(f) = self.next.take() {
            let size = f.ContentSize()?;
            if [size.Width as f32, size.Height as f32] != self.size {
                f.Close()?;
                return Err(DXGI_ERROR_INVALID_CALL.into());
            }
            self.frames.swap(0, 1);
            unsafe {
                let t: ID3D11Texture2D = f.Surface()?.cast::<IDirect3DDxgiInterfaceAccess>()?.GetInterface()?;
                card.context
                    .CopySubresourceRegion(&self.frames[0].pixels, 0, 0, 0, 0, &t, 0, None);
            }
            f.Close()?;
            (self.filmed, self.fresh) = (true, true);
        }
        if !self.filmed || (need == Need::Compare && !self.differs(card, &panes)?) {
            return Ok(false);
        }
        self.paint(card, &panes)?;
        self.drawn = panes;
        Ok(true)
    }
    /// Whether anything behind the glass looks other than in the frame before.
    fn differs(&self, card: &Card, panes: &[Pane]) -> Result<bool> {
        unsafe {
            card.context.Begin(&card.count);
            for r in panes.iter().filter_map(Pane::behind) {
                let n = Numbers {
                    area: array(r),
                    size: self.size,
                    ..Default::default()
                };
                card.draw(
                    &card.differ,
                    false,
                    self.frames.each_ref().map(|f| Some(f.view.clone())),
                    None,
                    &n,
                );
            }
            card.context.End(&card.count);
            // Nothing is written until the graphics card has got that far.
            let mut n = u64::MAX;
            loop {
                card.context.GetData(&card.count, Some(&mut n as *mut _ as _), 8, 0)?;
                if n != u64::MAX {
                    return Ok(n > 0);
                }
                std::thread::sleep(Duration::from_micros(100));
            }
        }
    }
    fn paint(&mut self, card: &Card, panes: &[Pane]) -> Result<()> {
        unsafe {
            if std::mem::take(&mut self.fresh) {
                card.context.GenerateMips(&self.frames[0].view);
            }
            let to = card.target(&self.swap.GetBuffer(0)?)?;
            let [w, h] = self.size;
            let mut parts = vec![];
            let put = |with, over, area: Rect, p: &Pane| {
                card.draw(
                    with,
                    over,
                    [Some(self.frames[0].view.clone()), None],
                    Some(&to),
                    &p.numbers(area, [w, h]),
                )
            };
            let all = |of: fn(&Part) -> bool| panes.iter().filter(move |p| of(&p.part));
            let lenses = || all(|p| matches!(p, Part::Lens(_)));
            let shades = || all(|p| matches!(p, Part::Shade(_)));
            lenses().for_each(|p| put(&card.lens, false, p.area(), p));
            let gone: Vec<Pane> = self.shades.iter().filter(|p| !panes.contains(p)).copied().collect();
            // Where a shadow was or is going to be, what was there before has to go.
            for p in gone.iter().chain(shades()) {
                let nothing = Pane {
                    part: Part::Shade(Shade {
                        blur: 1.0,
                        black: 0.0,
                        drop: 0.0,
                        grow: 0.0,
                    }),
                    ..*p
                };
                put(&card.shade, false, p.area(), &nothing);
            }
            // The spare part of one may lie on another, so with several each is painted once more without.
            lenses()
                .filter(|_| panes.len() > 1 || !gone.is_empty())
                .for_each(|p| put(&card.lens, false, p.shape.rect, p));
            shades().for_each(|p| put(&card.shade, true, p.area(), p));
            all(|p| matches!(p, Part::Card(_))).for_each(|p| put(&card.card, true, p.area(), p));
            for p in gone.iter().chain(lenses()).chain(shades()) {
                let area = p.area();
                let r = RECT {
                    left: area.x.max(0.0) as i32,
                    top: area.y.max(0.0) as i32,
                    right: area.right().min(w) as i32,
                    bottom: area.bottom().min(h) as i32,
                };
                if r.left < r.right && r.top < r.bottom {
                    parts.push(r);
                }
            }
            self.shades = shades().copied().collect();
            // The very first picture has to be a whole one.
            let some = if self.told { &mut parts[..] } else { &mut [] };
            let how = DXGI_PRESENT_PARAMETERS {
                DirtyRectsCount: some.len() as u32,
                pDirtyRects: some.as_mut_ptr(),
                ..Default::default()
            };
            self.swap.Present1(0, DXGI_PRESENT(0), &how).ok()
        }
    }
}

impl Drop for Stage {
    fn drop(&mut self) {
        let _ = self.session.Close();
        let _ = self.pool.Close();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn qt_tiles_share_one_shade_and_use_the_original_material() {
        let tile = |x, solid| LiveTile {
            x,
            y: 30.0,
            w: 120.0,
            h: 60.0,
            radius: 30.0,
            unit: 1.5,
            solid,
            role: 2,
            dark: 1,
        };
        let cards = panels(&[tile(0.0, 0.0), tile(135.0, 0.5), tile(270.0, 1.0)]);
        assert_eq!(cards.len(), 4);
        assert_eq!(cards[0].shape.rect, rect(0.0, 30.0, 390.0, 60.0));
        assert!(cards[0].part == Part::Shade(Make::Tile.shade(1.5)));
        for (p, solid) in cards[1..].iter().zip([0.0, 0.5, 1.0]) {
            assert!(p.part == Part::Card(Make::Tile.look(true, solid, 1.5)));
        }
        assert!(panels(&[]).is_empty());
    }
    #[test]
    fn light_tiles_and_search_retain_their_rims_but_follow_the_menu_tone() {
        for (role, make) in [(2, Make::Tile), (7, Make::Field), (8, Make::Night)] {
            for solid in [0.0, 0.5, 1.0] {
                let panes = panels(&[LiveTile {
                    x: 0.0, y: 0.0, w: 144.0, h: 64.0, radius: 32.0, unit: 1.5, solid, role, dark: 0,
                }]);
                let menu = Make::Menu.look(false, solid, 1.5);
                let expected = Look { light: menu.light, own: menu.own, ..make.look(false, solid, 1.5) };
                assert!(panes[1].part == Part::Card(expected));
            }
        }
    }
    #[test]
    fn flat_bar_has_no_group_shadow_or_infinite_exponent() {
        let panes = panels(&[LiveTile {
            x: 0.0,
            y: 0.0,
            w: 3840.0,
            h: 48.0,
            radius: 0.0,
            unit: 1.5,
            solid: 0.5,
            role: 0,
            dark: 1,
        }]);
        assert_eq!(panes.len(), 1);
        let bar = &panes[0];
        assert!(bar.part == Part::Lens(Make::Dock.look(true, 0.5, 1.5)));
        assert!(bar.numbers(bar.area(), [3840.0, 2160.0]).power.is_finite());
    }
    #[test]
    fn glass_that_comes_back_is_painted() {
        let pane = || {
            vec![Pane {
                shape: Shape {
                    rect: rect(0.0, 0.0, 9.0, 9.0),
                    radius: 2.0,
                },
                part: Part::Lens(Make::Dock.look(false, 0.5, 1.0)),
            }]
        };
        let mut drawn = vec![];
        assert_eq!(need(&pane(), &mut drawn, false), Need::Paint);
        drawn = pane();
        assert_eq!(need(&pane(), &mut drawn, false), Need::Nothing);
        assert_eq!(need(&pane(), &mut drawn, true), Need::Compare);
        assert_eq!(need(&[], &mut drawn, true), Need::Nothing);
        assert_eq!(need(&pane(), &mut drawn, false), Need::Paint);
    }
    #[test]
    fn thin_glass_watches_all_it_shows() {
        let l = Make::Label.look(false, 0.5, 2.0);
        let pane = Pane {
            shape: Shape {
                rect: rect(100.0, 500.0, 400.0, 52.0),
                radius: 26.0,
            },
            part: Part::Card(l),
        };
        let r = pane.behind().unwrap();
        assert!(r.y <= 552.0 - 2.0 * REACH && r.bottom() >= 500.0 + 2.0 * REACH);
        assert!(r.x > 50.0);
    }
    const ALL: [Make; 9] = [
        Make::Dock,
        Make::Switcher,
        Make::Tile,
        Make::Menu,
        Make::Dialog,
        Make::Label,
        Make::Note,
        Make::Field,
        Make::Night,
    ];
    /// Clear enough to see what is behind it unless it was made solid, and always readable over the
    /// worst of that.
    #[test]
    fn no_glass_is_dense() {
        use Make::*;
        let linear = |v: f32| ((v + 0.055) / 1.055).powf(2.4) + 0.05;
        for (dark, step) in [false, true].into_iter().flat_map(|d| (0..=20).map(move |n| (d, n))) {
            let solid = step as f32 / 20.0;
            for make in ALL {
                let l = make.look(dark, solid, 1.0);
                for (light, own) in l.light.into_iter().zip(l.own) {
                    assert!(
                        solid > 0.5 || light >= 0.4 && own <= 0.42 && l.blur <= 6.0,
                        "{make:?} {dark} {solid} {l:?}"
                    );
                    assert!(
                        light + own <= 1.0,
                        "{make:?} {dark} {solid} loses what is bright behind it"
                    );
                    assert!(
                        light * l.colour < 0.95,
                        "{make:?} {dark} {solid} is more colourful than what is behind it"
                    );
                    // Writing is black or white at .9, and pure white on Spotlight. Tiles are as light as on a Mac.
                    let contrast = match make {
                        Menu | Dialog | Label | Note if !dark => linear(own) / linear(own * 0.1),
                        Menu | Dialog | Label | Note => linear(0.9 + 0.1 * (light + own)) / linear(light + own),
                        Field | Night => linear(1.0) / linear(light + own),
                        Switcher if !dark => {
                            let b = own * (1.0 - UNDER) + UNDER;
                            linear(b) / linear(b * 0.1)
                        }
                        Switcher => {
                            let b = (light + own) * (1.0 - UNDER);
                            linear(0.9 + 0.1 * b) / linear(b)
                        }
                        _ => 9.0,
                    };
                    assert!(contrast >= 3.0, "{make:?} {dark} {solid} {contrast}");
                }
            }
        }
    }
    #[test]
    fn glass_goes_from_clear_to_solid() {
        for (dark, make) in [false, true].into_iter().flat_map(|d| ALL.map(|m| (d, m))) {
            let at = |solid: f32| make.look(dark, solid, 1.0);
            let who = format!("{make:?} {dark}");
            for i in 0..2 {
                let [light, own] = [|l: Look, i: usize| l.light[i], |l: Look, i: usize| l.own[i]]
                    .map(|f| [0.0, 0.25, 0.5, 0.75, 1.0].map(|s| f(at(s), i)));
                assert!(
                    light.is_sorted_by(|a, b| a > b) && own.is_sorted_by(|a, b| a < b),
                    "{who} {light:?} {own:?}"
                );
                assert!(light[4] <= 0.1, "{who} is not solid");
                // Tiles have white writing in both modes, so they may not get brighter over white.
                assert!(make != Make::Tile || light[0] + own[0] <= light[2] + own[2], "{who}");
            }
            assert!(at(0.0).blur <= at(0.5).blur * 0.7, "{who} is as soft as ever");
            assert_eq!((at(-3.0), at(9.0)), (at(0.0), at(1.0)));
        }
        let l = Make::Dock.look(false, 0.0, 1.0);
        assert!(l.light[0] >= 0.9 && l.own[0] <= 0.03 && l.blur <= 0.5, "{l:?}");
        // The Recycle Bin is white.
        let l = Make::Dock.look(false, 1.0, 1.0);
        assert!(l.light[0] + l.own[0] <= 0.8, "{l:?}");
        // What was fitted to macOS stays where it was.
        let l = Make::Dock.look(false, 0.5, 1.0);
        assert_eq!((l.light, l.own, l.blur, l.colour), ([0.73; 2], [0.156; 2], 4.0, 1.25));
        let l = Make::Field.look(true, 0.5, 2.0);
        assert_eq!(
            (l.light, l.own, l.blur, l.colour),
            ([0.42, 0.52], [0.02, 0.05], 10.0, 1.25)
        );
    }
    /// A mistake in them would otherwise only show as glass that never comes alive.
    #[test]
    fn shaders_compile() {
        compile(s!("corner"), s!("vs_4_0")).unwrap();
        for name in [s!("differ"), s!("lens"), s!("card"), s!("shade")] {
            compile(name, s!("ps_4_0")).unwrap();
        }
        assert_eq!(size_of::<Numbers>() % 16, 0);
    }
}
