//! ponieshell/colors.py. The QML surfaces still use NPal.qml, M3.qml and Bar.qml
//! from PonieShadowShell f311fd2 directly.
use std::collections::BTreeMap;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Rgba(pub f64, pub f64, pub f64, pub f64);
pub type Palette = BTreeMap<&'static str, Rgba>;

// PonieShadowShell f311fd2, hyprquickpaper/commands.sh + waybar.css.
// Matugen 4.2.0, src/color/color.rs: get_scored_colors_from_image,
// --source-color-index 0, default dark primary_container (the seed for both modes).
pub fn wallpaper_accent(path: &std::path::Path) -> Option<String> {
    use image::imageops::{resize, FilterType};
    use material_colors::{
        color::Argb,
        dynamic_color::{DynamicScheme, Variant},
        hct::Cam16,
        quantize::{Quantizer, QuantizerCelebi},
        score::Score,
    };

    // Windows also supplies extensionless TranscodedWallpaper files. Fail
    // back to palette.json instead of panicking on partial or broken images.
    let rgba = image::ImageReader::open(path)
        .ok()?
        .with_guessed_format()
        .ok()?
        .decode()
        .ok()?
        .into_rgba8();
    // commands.sh checks mean HCL chroma (max - min), not HSL saturation.
    let sample = resize(&rgba, 64, 64, FilterType::Lanczos3);
    let chroma: u32 = sample
        .pixels()
        .map(|pixel| {
            let [r, g, b, _] = pixel.0;
            u32::from(r.max(g).max(b) - r.min(g).min(b))
        })
        .sum();
    let (source, variant) = if chroma * 100 < 7 * 255 * 64 * 64 {
        (Argb::new(255, 128, 128, 128), Variant::Monochrome)
    } else {
        let thumb = resize(&rgba, 112, 112, FilterType::Triangle);
        let pixels: Vec<_> = thumb
            .pixels()
            .filter_map(|p| {
                let [r, g, b, a] = p.0;
                (a == 255).then(|| Argb::new(a, r, g, b))
            })
            .collect();
        if pixels.is_empty() {
            return None;
        }
        let mut colors = QuantizerCelebi::quantize(&pixels, 128).color_to_count;
        colors.retain(|&color, _| Cam16::from(color).chroma >= 5.0);
        let ranked = Score::score(&colors, None, None, None);
        (*ranked.first()?, Variant::TonalSpot)
    };
    let scheme = DynamicScheme::by_variant(source, &variant, true, None);
    Some(scheme.primary_container().to_hex_with_pound())
}

#[test]
fn matugen_wallpaper_accents() {
    // Matugen 4.2.0 --dry-run -j hex, primary_container.default.color.
    // The monochrome branch uses the seed from commands.sh.
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("TranscodedWallpaper");
    for (rgb, expected) in [
        ([195u8, 94, 33], "#703716"),
        ([67, 153, 99], "#12512e"),
        ([168, 77, 200], "#5e386a"),
        ([128, 128, 128], "#d4d4d4"),
        ([13, 13, 16], "#d4d4d4"),
    ] {
        image::RgbImage::from_pixel(137, 86, image::Rgb(rgb))
            .save_with_format(&path, image::ImageFormat::Png)
            .unwrap();
        assert_eq!(wallpaper_accent(&path).as_deref(), Some(expected));
    }
}

#[test]
fn missing_or_corrupt_wallpaper_uses_saved_theme() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("missing.jpg");
    assert_eq!(wallpaper_accent(&path), None);
    std::fs::write(&path, b"partial image").unwrap();
    assert_eq!(wallpaper_accent(&path), None);
}

fn channel(v: f64) -> u8 {
    (v * 255.).round_ties_even().clamp(0., 255.) as u8
}
pub fn parse(value: &str, fallback: &str) -> Rgba {
    fn decode(text: &str) -> Option<u32> {
        let text = text.strip_prefix('#').unwrap_or(text);
        if text.len() != 6 || !text.bytes().all(|c| c.is_ascii_hexdigit()) {
            return None;
        }
        u32::from_str_radix(text, 16).ok()
    }
    let n = decode(value.trim())
        .or_else(|| decode(fallback))
        .unwrap_or(0x9ec9bd);
    let f = |idx: u32| ((n >> idx) & 255) as f64 / 255.;
    Rgba(f(16), f(8), f(0), 1.)
}
fn color(text: &str) -> Rgba {
    parse(text, "#9ec9bd")
}

impl Rgba {
    pub fn hex(self) -> String {
        format!(
            "#{:02x}{:02x}{:02x}",
            channel(self.0),
            channel(self.1),
            channel(self.2)
        )
    }
    pub fn css(self) -> String {
        if self.3 >= 0.9995 {
            return self.hex();
        }
        let a = if (self.3 * 100. - (self.3 * 100.).round_ties_even()).abs() < 0.05 {
            format!("{:.2}", self.3)
        } else {
            format!("{:.3}", self.3)
                .trim_end_matches('0')
                .trim_end_matches('.')
                .to_owned()
        };
        format!(
            "rgba({}, {}, {}, {a})",
            channel(self.0),
            channel(self.1),
            channel(self.2)
        )
    }
    pub fn alpha(self, a: f64) -> Self {
        Self(self.0, self.1, self.2, a.clamp(0., 1.))
    }
    pub fn hsl(self) -> (f64, f64, f64) {
        let Self(r, g, b, _) = self;
        let hi = r.max(g).max(b);
        let lo = r.min(g).min(b);
        let l = (hi + lo) / 2.;
        let d = hi - lo;
        if d.abs() < 1e-12 {
            return (-1., 0., l);
        }
        let s = if l > 0.5 {
            d / (2. - hi - lo)
        } else {
            d / (hi + lo)
        };
        let h = if hi == r {
            (g - b) / d + if g < b { 6. } else { 0. }
        } else if hi == g {
            (b - r) / d + 2.
        } else {
            (r - g) / d + 4.
        };
        ((h / 6.).rem_euclid(1.), s.clamp(0., 1.), l.clamp(0., 1.))
    }
    pub fn hsla(h: f64, s: f64, l: f64, a: f64) -> Self {
        let (h, s, l) = (h.max(0.) % 1., s.clamp(0., 1.), l.clamp(0., 1.));
        let m2 = if l <= 0.5 {
            l * (1. + s)
        } else {
            l + s - l * s
        };
        let m1 = 2. * l - m2;
        let value = |h: f64| {
            let h = h.rem_euclid(1.);
            if s == 0. {
                l
            } else if h < 1. / 6. {
                m1 + (m2 - m1) * h * 6.
            } else if h < 0.5 {
                m2
            } else if h < 2. / 3. {
                m1 + (m2 - m1) * (2. / 3. - h) * 6.
            } else {
                m1
            }
        };
        Self(
            value(h + 1. / 3.),
            value(h),
            value(h - 1. / 3.),
            a.clamp(0., 1.),
        )
    }
    fn brightness(self, factor: f64, lighter: bool) -> Self {
        let pct = (factor * 100.).round_ties_even();
        if pct <= 0. {
            return self;
        }
        if pct < 100. {
            return self.brightness(100. / pct, !lighter);
        }
        let Self(r, g, b, a) = self;
        let hi = r.max(g).max(b);
        let lo = r.min(g).min(b);
        let delta = hi - lo;
        let mut sat = if hi == 0. { 0. } else { delta / hi };
        let v = if lighter {
            let old = channel(hi) as f64;
            if old == 0. {
                let x = pct.min(255.) / 255.;
                return Self(x, x, x, a);
            }
            let next = old * pct / 100.;
            if next > 255. {
                sat = (sat - (next - 255.) / 255.).max(0.);
                1.
            } else {
                next / 255.
            }
        } else {
            (hi * 100. / pct).clamp(0., 1.)
        };
        if sat == 0. {
            return Self(v, v, v, a);
        }
        let (rc, gc, bc) = ((hi - r) / delta, (hi - g) / delta, (hi - b) / delta);
        let h = if r == hi {
            bc - gc
        } else if g == hi {
            2. + rc - bc
        } else {
            4. + gc - rc
        };
        let h = (h / 6.).rem_euclid(1.) * 6.;
        let f = h.fract();
        let (p, q, t) = (
            v * (1. - sat),
            v * (1. - sat * f),
            v * (1. - sat * (1. - f)),
        );
        let [r, g, b] = [
            [v, t, p],
            [q, v, p],
            [p, v, t],
            [p, q, v],
            [t, p, v],
            [v, p, q],
        ][h as usize % 6];
        Self(r, g, b, a)
    }
    pub fn lighter(self, k: f64) -> Self {
        self.brightness(k, true)
    }
    pub fn darker(self, k: f64) -> Self {
        self.brightness(k, false)
    }
    pub fn mix(self, b: Self, k: f64) -> Self {
        let f = |x: f64, y: f64| x + (y - x) * k;
        Self(f(self.0, b.0), f(self.1, b.1), f(self.2, b.2), 1.)
    }
    pub fn lum(self) -> f64 {
        0.299 * self.0 + 0.587 * self.1 + 0.114 * self.2
    }
    pub fn lift(self, target: f64) -> Self {
        let mut k = 0.;
        let white = color("#ffffff");
        while k < 0.9 && self.mix(white, k).lum() < target {
            k += 0.05
        }
        self.mix(white, k)
    }
    pub fn accent_hi(self) -> Self {
        let (h, s, l) = self.hsl();
        Self::hsla(
            h.max(0.),
            if s < 0.08 { s } else { s.clamp(0.42, 0.85) },
            l.clamp(0.7, 0.82),
            1.,
        )
    }
}

pub fn m3(seed: &str) -> Palette {
    let seed = color(seed);
    let primary = seed.lift(0.62);
    let tertiary = seed.mix(color("#e8a87c"), 0.55).lift(0.6);
    let white = color("ffffff");
    let mut p = Palette::from([
        ("seed", seed),
        ("primary", primary),
        ("tertiary", tertiary),
        ("ink_primary", seed.mix(color("000000"), 0.82)),
        ("primary_container", primary.mix(color("151718"), 0.68)),
        ("ink_primary_c", primary.mix(white, 0.55)),
        ("secondary_container", primary.mix(color("1b1d1e"), 0.8)),
        ("ink_secondary_c", primary.mix(white, 0.7)),
        ("secondary", primary.mix(color("c8c8c8"), 0.45)),
        ("tertiary_container", tertiary.mix(color("151718"), 0.68)),
        ("ink_tertiary_c", tertiary.mix(white, 0.6)),
        ("inverse_primary", seed.mix(color("000000"), 0.35)),
    ]);
    for (key, base, amt) in [
        ("surface", "111213", 0.035),
        ("surface_low", "17181a", 0.04),
        ("surface_c", "1f2023", 0.055),
        ("surface_high", "292a2e", 0.065),
        ("surface_highest", "333539", 0.075),
        ("surface_lowest", "0c0d0e", 0.03),
        ("surface_bright", "38393c", 0.08),
    ] {
        p.insert(key, color(base).mix(seed, amt));
    }
    for (key, base) in [
        ("error", "ffb4ab"),
        ("error_container", "93000a"),
        ("ink_error_c", "ffdad6"),
        ("inverse_surface", "e3e2e2"),
        ("ink", "e5e3e3"),
        ("ink_dim", "b6b8ba"),
        ("outline", "8c8f92"),
        ("outline_variant", "3b3e42"),
    ] {
        p.insert(key, color(base));
    }
    p.insert("stage_top", p["surface_high"].mix(primary, 0.14));
    p.insert("stage_bottom", p["surface_low"]);
    p
}

pub fn npal(seed: &str, theme: &str, alpha: f64, card_alpha: f64, flat: bool, sq: bool) -> Palette {
    let (h, s, _) = color(seed).hsl();
    let mono = h < 0. || s < 0.1;
    let hue = if h < 0. { 0.55 } else { h };
    let sat = if mono { 0. } else { s.clamp(0.35, 0.85) };
    let light = theme == "white";
    let a = if flat { 1. } else { alpha.clamp(0., 1.) };
    let hs = |s, l| Rgba::hsla(hue, s, l, 1.);
    let base = match theme {
        "black" => Rgba(0., 0., 0., a),
        "graphite" => Rgba(0.16, 0.16, 0.17, a),
        "slate" => Rgba::hsla(0.6, 0.22, 0.17, a),
        "white" => Rgba(0.96, 0.96, 0.965, a),
        "tinted" => hs(sat * 0.55, 0.17).alpha(a),
        _ => hs(if mono { 0. } else { 0.12 }, 0.1).alpha(a),
    };
    let min = if light {
        base
    } else {
        hs(sat * 0.42, 0.17).alpha(a)
    };
    let surface = if theme == "shell" && sq { min } else { base };
    let white = color("ffffff");
    let overlay = if light { color("000000") } else { white };
    let card_base = if light {
        white
    } else {
        surface
            .alpha(1.)
            .lighter(if theme == "black" { 2.6 } else { 1.75 })
    };
    let card = card_base.alpha(if flat { 1. } else { card_alpha });
    Palette::from([
        ("primary", hs(sat, if light { 0.36 } else { 0.78 })),
        (
            "ink_primary",
            if light { white } else { hs(sat.min(0.5), 0.13) },
        ),
        (
            "container",
            if light {
                hs(sat * 0.5, 0.86)
            } else {
                hs(sat * if theme == "tinted" { 0.55 } else { 0.35 }, 0.25)
            },
        ),
        (
            "ink_container",
            if light {
                hs(sat, 0.2)
            } else {
                hs(sat * 0.6, 0.88)
            },
        ),
        ("base_surface", base),
        ("min_surface", min),
        ("surface", surface),
        ("card_base", card_base),
        ("card", card),
        (
            "card_hi",
            if light {
                hs(sat * 0.3, 0.9)
            } else {
                card.lighter(1.3)
            },
        ),
        ("fg", color(if light { "16171a" } else { "ecedee" })),
        ("dim", color(if light { "5a5e66" } else { "a9adb2" })),
        ("track", overlay.alpha(0.12)),
        ("line", overlay.alpha(if light { 0.08 } else { 0.06 })),
    ])
}

pub fn logo(kind: &str, name: &str, primary: Rgba) -> [String; 4] {
    match name {
        "theme" => {
            return [
                primary.lighter(1.5).hex(),
                primary.hex(),
                primary.darker(1.7).hex(),
                primary.hex(),
            ]
        }
        "white" => ["#ffffff", "#e6e6ec", "#9c9caa", "#d8d8e0"],
        "gold" => ["#fff6e4", "#ffb35c", "#ff8a3d", "#ff9d4d"],
        "ice" => ["#f2fbff", "#7fd0ff", "#3d6bff", "#6fbfff"],
        "rose" => ["#fff0f5", "#ff7aa8", "#8a3dff", "#ff6f9f"],
        "violet" => ["#f6f0ff", "#b58cff", "#5b3dff", "#9d7bff"],
        _ if kind == "moon" => ["#ffffff", "#b9bfd8", "#8a93d8", "#cfd6ff"],
        _ => ["#fff6e4", "#ffb35c", "#a46bff", "#ff9d4d"],
    }
    .map(str::to_owned)
}
