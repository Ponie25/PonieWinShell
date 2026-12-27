# Liquid Glass in PonieShell

## Appearance in Golden Gate

In Settings → Appearance → Themes, choose Light, Dark or Auto. Auto follows the Windows app color scheme. The sun or moon next to Edit in Control Center switches to the opposite manual mode. Choose Auto in Settings to resume tracking Windows.

Both controls write the existing `color-mode` file. The shell and Settings use the same palette even when glass effects are disabled. Switching to Shadow restores its saved widget and notification palettes.

### Wallpaper accent

Golden Gate derives its accent from the current Windows wallpaper. Like DarkShadow f311fd2 (`quickshell/hyprquickpaper/commands.sh` and `config/matugen/templates/waybar.css`), it uses the default dark `primary_container` as its seed. The wallpaper worker calls the same image and material-colors libraries as [Matugen 4.2.0](https://github.com/InioX/matugen/tree/v4.2.0). The 64 × 64 mean chroma test runs in Rust and selects the monochrome scheme below 7%. The image branch uses the 112 × 112 Triangle resize, Celebi quantization and first ranked color from Matugen. Light and Dark then apply the original NPal saturation and lightness rules.

Vibe temporarily takes precedence when cover colors are enabled and available. Settings receives the same live seed as the shell. An unreadable image falls back to the saved accent. No external process runs and the saved Shadow palette stays intact.

## Live Glass in Golden Gate

Open Appearance → Themes → Golden Gate → Live Glass · RustyMacOS. The switch stores `settings_app.liveGlass` and defaults to off. The independent `liveSolid` percentage corresponds to RustyMacOS `Config.glass` and defaults to 50. Turning the switch off restores the saved tint, opacity and Control Center blur. Shadow, Lite, Gaming and Reduce transparency suspend the live renderer.

The native build uses the [RustyMacOS renderer at 1b5ebe57](https://github.com/ndhuy05/RustyMacOS/tree/1b5ebe57fdeaf15b4d54139ca11832b4332127ba/vendor/smooth-compose/src) in `native/src/live_glass.rs` and the original `lens.hlsl`. Qt provides physical bounds and animation updates instead of RustyMacOS's single overlay. Each visible monitor shares one Windows Graphics Capture session and one D3D11 swap chain. The host displays the finished surface below Qt. The regular material stays in place until the first frame arrives and during device recovery. The bar uses independent lenses to preserve its gaps. The Windows layout and controls stay in place. Light tiles, fields and night panels use the light menu tint while retaining their own lens geometry.

Frames stay in GPU resources and are never saved by Live Glass. While active, participating windows are excluded from capture, including other screen sharing and screenshot tools. Turn the option off before sharing the shell. The reference app's temporary screenshot hotkey is not installed.

## Golden Gate on Windows

The optional `shellTheme` value `golden` keeps the Liquid Glass surfaces and Windows actions. The visual reference is [macOS 27](https://support.apple.com/en-euro/guide/mac-help/mchlp1225/27/mac/27) and the behavior of WacOS 2.0 Golden Gate (4b5bfec). No WacOS implementation or assets are included.

- Golden Gate control tiles follow the supplied iPhone reference IMG_3120.PNG (1320 × 2868). The reference has a 225 px cell, a 498 px double tile, a 36 px-equivalent media route button on this grid and an off-state grey of 60 on a background of 10. Preserve the user's Windows grid and navigation. Use the sampled grey only on dark backdrops. Pale tiles share the light glass tint and use the shadow cap from Shadow.qml. Full-width volume and microphone rows keep the slider's 32-point height and retain the stronger shadow for contrast at the fill boundary. The media route button and right-click on Sound use the Windows output chooser.
- The Themes page stores `glassTint` as 0–100, default 0. Clear uses the measured zero-tint opacity in material.js before compositing the edge and touch light. Free-standing Control Center tiles use the size, offset and six shadow weights of PonieShadowShell f311fd2 Shadow.qml in one Qt RectangularShadow, bounded by the grid gutter. DWM owns the live backdrop. The separate opacity control affects the whole lens. Reduce transparency bypasses Clear. Classic and Regular ignore both Golden Gate options.
- The local changes to the Qt shader pair add the same final uniform to both blocks. Rebuild both QSBs in the MSVC environment with Qt qsb, using GLSL 300 es and 330, HLSL 50 with offline compilation and MSL 12. Regenerating upstream sources requires reapplying this change.
- Appearance sets the foreground for the whole shell. Desktop colors still show through the material, without independently switching the foreground on individual panels.
- The optional `glassSprings` flag defaults to true. Motion.js uses the underdamped unit step from the [Apple spring model](https://developer.apple.com/videos/play/wwdc2023/10158/) and the existing Qt spline builder. The shell and Settings retain their own motion controls. No animation timer is added.
- Control Center uses the existing four-column editor, including the Windows audio output selector. Existing user layouts have priority over defaults.

## Shared material

The material comes from [shayann07/liquidglass, Qt Quick port](https://github.com/shayann07/liquidglass/tree/448acca07b8e0f13c7d318ee561f3bdfb6202f93/ports/qt) at revision 448acca07b8e0f13c7d318ee561f3bdfb6202f93. See LICENSE and NOTICE (Apache-2.0). This is an independent Qt implementation.

- The upstream optical functions in material.js, GlassEffect.qml and the GLSL shaders supply the optical model. GlassSurface.qml updates uniforms synchronously after construction to avoid queued calls on destroyed QML loaders. qmldir also registers the local PanelGlass adapter.
- The [GlassStyle presets](https://github.com/shayann07/liquidglass/blob/448acca07b8e0f13c7d318ee561f3bdfb6202f93/liquidglass/src/commonMain/kotlin/com/wexpa/liquidglass/GlassStyle.kt) and [GlassMaterial coefficients](https://github.com/shayann07/liquidglass/blob/448acca07b8e0f13c7d318ee561f3bdfb6202f93/liquidglass/src/commonMain/kotlin/com/wexpa/liquidglass/GlassMaterial.kt) at the same revision supply separate transfers for menu, sheet, Dock and Control Center surfaces. These are independent mobile measurements, not Apple macOS constants.
- ShellGlass sends passive press positions to the upstream touch effect. Regular text surfaces interpolate standard and high tint by local opposing wallpaper brightness. Tile colour combines the system background and inactive tile in one pass. Its neutral ramp is bounded using the [WCAG text contrast target](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html). This is an estimate, not a contrast guarantee over every possible application or texture. Reduced transparency uses the normal upstream frost endpoint.
- The [macOS Control Center illustration](https://support.apple.com/guide/mac-help/quickly-change-settings-mchl50f94f8f/mac) informed grid sizes and label hierarchy. The app keeps Windows controls, custom layouts and a bottom navigation strip. Inside a sheet, fills replace additional glass as recommended in [Meet Liquid Glass](https://developer.apple.com/videos/play/wwdc2025/219/). Notification and history opacity remain separate from the shell glass control.
- Alpha applies once to the rendered glass. The Settings slider uses whole percentages with the default rounded from GlassStyle.systemBackdrop (0.639). Text and icons remain opaque. The rectangular fallback is restored when an effect unloads or fails. Small controls use a double-resolution [smooth Qt layer](https://doc.qt.io/qt-6/qml-qtquick-item.html#layer.smooth-prop) without the additional outside contour. The 2-device-pixel shader sampling pad belongs to the effect, not to the displayed rectangle.
- With Live Glass off, Windows 11 uses a [host backdrop brush](https://learn.microsoft.com/en-us/uwp/api/windows.ui.composition.compositor.createhostbackdropbrush) behind each visible lens when blur is enabled. A nonactivating compositor window follows the actual Qt corner radii, transforms, scroll clips and DPI. Gaps stay clear. ShellGlass registers the active lenses across windows, including the bar, dock, widgets, popups, notifications and capture controls. Settings also registers its main sheet. Preview swatches and wallpaper providers stay local. Windows share a compositor and reuse their sprite, shape and clip objects during animation. Unsupported configurations use normal alpha composition. The host brush rejects affine transforms and the compositor does not support a displacement-map effect. GlassOptics uses the public [DWM thumbnail API](https://learn.microsoft.com/en-us/windows/win32/api/dwmapi/nf-dwmapi-dwmregisterthumbnail) to project small live source rectangles beneath the brush instead. Straight edges and the four inscribed corner patches approximate the resting profile in liquidglass.frag (0.6R band, restSourceMeasured and foldSource). Windows performs the live composition and blur. This is a piecewise approximation, not per-pixel refraction of the window inside the Qt shader.
- A registered Windows host supplies the actual backdrop from the first frame. The material stays the same when DWM adds or drops edge patches. The first intersecting window must cover the tile to supply patches. Partial overlap, motion and protected sources retain the host brush. DWM maps are discarded on close.
- Qt renders the rim, highlights and tint over that brush. A transparent 1×1 input selects the shader's base colour. The standard measured tint node supplies the regular finish. For the linear part of the transfer, the straight tint includes lift divided by tint alpha, with the existing tile contrast calculation kept separate. The opacity control still applies once to this overlay. Windows composites the colours underneath it. Qt cannot read host brush pixels for per-pixel contrast analysis, chroma correction or full optical refraction of applications. The glass path never records the screen or polls for frames.
- When native blur is disabled or unavailable, the shader uses the supplied scene or a scaled wallpaper. This fallback cannot reproduce application windows or live wallpaper. Reduce Transparency, preview swatches and source-only providers retain their local sources.
- Solid host backgrounds remain available for the software renderer, missing wallpaper or shader failure. Minimal, Lite and Gaming modes bypass glass. Choosing DarkShadow leaves per-component colors and other customizations intact.

The design follows [Apple Materials](https://developer.apple.com/design/human-interface-guidelines/materials) for legible foreground content and separation of controls from content. [Figma layer effects](https://help.figma.com/hc/en-us/articles/360041488473-Apply-effects-to-layers) informed the visual review. Neither is a source for the numeric shader parameters.

## Motion and layout

[Animate with springs](https://developer.apple.com/videos/play/wwdc2023/10158/) shows a spring with a 0.5 second duration and zero bounce. Motion.js normalizes that critically damped response for a finite Qt animation. The pager and its selection indicator share the same progress. Reversals start from the current positions, and the viewport clips each page during travel. The panel keeps the same geometry for controls, audio, overview, history and editing. Long pages scroll inside the viewport. With animations off navigation is immediate. This is an approximation of the public motion model, not a claim of measured macOS timings.

## Shader build

Run from this directory with Qt 6.12.1 qsb and Windows SDK fxc on PATH. Precompiled Direct3D 11 bytecode avoids runtime HLSL compilation when opening new shell windows.

~~~powershell
foreach ($ext in "frag","vert") {
    $file = "shaders/liquidglass.$ext"
    qsb --glsl "300 es,330" --hlsl 50 --msl 12 --fxc -o "$file.qsb" "$file"
    if ($LASTEXITCODE) { throw "Failed to compile $file" }
}
~~~

## Validation

Use an isolated test profile. Change DarkShadow to Liquid Glass, toggle Reduce transparency, switch back and reopen Settings. Verify that the choices persist. Check the theme swatch and a test notification with bright and dark wallpaper, in both light and dark notification palettes. Check that disabling glass unloads the lenses. Run the native services UI tests using the D3D11 and offscreen software backends. Check the logs for QML warnings as well as test failures.

Test Control Center on the interactive Windows 11 desktop with a separate window behind it. Move text and fine stripes across a tile and a gap. The detail should blur inside the tile and remain sharp outside. Close the popup and check that the host disappears. Qt-only grabs exclude the compositor layer.

Check all four navigation buttons in both directions, a jump from the first to the last, and repeated changes before the animation settles. Record the real position at input time and verify the panel width, height and navigation baseline remain fixed. Exercise the history with zero and many messages. Repeat with animation disabled and with DarkShadow.
