import QtQuick
import PonieShell.Glass 1.0
import LiquidGlass
import "material.js" as Material

// Windows supplies the live backdrop throughout motion and at rest.
// A late change in DWM edge mapping must never replace the panel material.
Loader {
    id: plate
    anchors.fill: parent
    enabled: false
    // Register the lens itself, never the preview image or a wallpaper provider.
    property bool nativeBlur: false
    property bool liveGlass: false
    property real liveSolid: 0.5
    readonly property bool liveActive: liveGlass && (optics.liveActive ?? false)
    readonly property bool useHost: nativeBlur || liveGlass
    onLiveGlassChanged: optics?.requestSync?.()
    onLiveSolidChanged: if (liveGlass) optics?.requestSync?.()
    onDarkChanged: if (liveGlass) optics?.requestSync?.()
    onMaterialRoleChanged: if (liveGlass) optics?.requestSync?.()
    GlassAnchor {
        id: optics
        readonly property bool liveScene: backdropAvailable && plate.useHost &&
                                          !plate.reduce && !plate.sourceOnly
        visible: plate.useHost && plate.active && plate.painted && !plate.reduce && !plate.sourceOnly
    }
    property bool on: true
    property bool dark: true
    property bool textPanel: true
    property real corner: parent?.radius ?? 0
    property url wallpaper
    property Item scene: null
    property bool sourceOnly: false
    property bool fineEdges: materialRole === "tile" || materialRole === "control" || materialRole === "dock"
    readonly property bool painted: item?.painted ?? false
    property bool reduce: false
    // Negative leaves the existing Regular material untouched.
    property real clearTint: -1
    property var lensColor: null
    property bool sampleInk: false
    property real backgroundTone: -1
    // The dynamic bar reuses its full-width base for choosing ink, even
    // while only its individual groups paint. Sample once per window show.
    readonly property bool sampling: sampleInk && on && !!win?.visible && clearTint >= 0 &&
                                     !reduce && optics.backdropAvailable
    function updateInk() {
        if (sampling) backgroundTone = optics.sampleLuminance()
    }
    onSamplingChanged: {
        if (sampling) Qt.callLater(updateInk)
        else backgroundTone = -1
    }
    property string materialRole: "regular"
    property point contact: Qt.point(width / 2, height / 2)
    property real pressure: 0
    // The host may provide the brightest (or darkest) sample under text.
    property var backdropTone: null
    // Sibling controls can sample the same raw wallpaper without sampling the
    // painted parent, or decoding a wallpaper per button.
    readonly property Item sourceImage: item?.readyImage ?? null
    readonly property var win: Window.window
    readonly property bool gpu: GraphicsInfo.api !== GraphicsInfo.Software &&
                                GraphicsInfo.api !== GraphicsInfo.Unknown
    active: on && visible && width > 0 && height > 0 && !!win && win.visible
    sourceComponent: Item {
        id: layerRoot
        // With precompiled QSB on D3D11 the status can stay Uncompiled
        // while the effect is rendering. Match the fallback test below.
        readonly property bool painted: plate.liveActive || (!!lens.item && lens.item.shaderStatus !== ShaderEffect.Error)
        readonly property Item readyImage: wall.status === Image.Ready ? wall : null
        // Track the panel's resting position, without a permanent animation
        // timer. Entrance scales and translations move the complete lens.
        readonly property point offset: {
            if (!plate.win) return Qt.point(0, 0)
            const s = plate.win.screen
            let x = plate.win.x - (s?.virtualX ?? 0), y = plate.win.y - (s?.virtualY ?? 0)
            for (let p = plate; p && p !== plate.win.contentItem; p = p.parent) {
                x += p.x
                y += p.y
            }
            return Qt.point(Math.round(x), Math.round(y))
        }
        Rectangle {
            id: neutral
            anchors.fill: parent
            visible: false
            color: "transparent"
        }
        Image {
            id: wall
            visible: false
            source: plate.gpu && !plate.scene && !optics.liveScene ? plate.wallpaper : ""
            asynchronous: true
            sourceSize.width: 1280
            fillMode: Image.PreserveAspectCrop
            x: -layerRoot.offset.x
            y: -layerRoot.offset.y
            width: plate.win?.screen?.width ?? layerRoot.width
            height: plate.win?.screen?.height ?? layerRoot.height
        }
        Loader {
            id: lens
            anchors.fill: parent
            active: !plate.liveActive && !plate.sourceOnly && plate.gpu &&
                    (optics.liveScene || !!plate.scene || wall.status === Image.Ready)
            sourceComponent: GlassSurface {
                // Nested grid cells move in the Flickable's coordinate system.
                // Only re-map on geometry changes, never on a per-frame timer.
                readonly property point origin: !optics.liveScene && plate.scene ? layerRoot.offset : Qt.point(0, 0)
                onOriginChanged: if (effectReady) updateSourceRect()
                hostBackdrop: optics.liveScene
                backdrop: optics.liveScene ? neutral : (plate.scene ?? wall)
                radius: plate.corner
                dark: plate.dark
                backdropColor: plate.lensColor ?? (dark ? "black" : "white")
                tint: plate.lensColor ? [plate.lensColor.r, plate.lensColor.g, plate.lensColor.b,
                                          Material.measuredOpacity(dark, tintAmount)] : null
                windowAlpha: plate.opacity
                materialRole: plate.materialRole
                contact: plate.contact
                pressure: plate.pressure
                // Interpolate the port's measured standard and high-tint
                // nodes by the local backdrop brightness opposing the ink.
                readonly property real opposingTone: {
                    // Use the measured standard node for the live material.
                    // Tiles retain their existing bright-background contrast budget.
                    if (optics.liveScene) return plate.materialRole === "tile" ? 1 : 0
                    if (!plate.textPanel) return 0
                    if (!plate.backdropTone || !plate.win?.screen || plate.reduce) return 1
                    const screen = plate.win.screen
                    return plate.backdropTone(layerRoot.offset, width, height, screen, dark)
                }
                readonly property bool customTint: !plate.reduce && plate.clearTint >= 0
                tintAmount: customTint ? plate.clearTint * 100 : 50 + 50 * opposingTone
                // Clear selects the material's measured zero-tint node. Only
                // the separate lens opacity control can remove its coverage.
                clearLens: customTint
                fillAlpha: customTint ? Material.nodes3(Material.measuredOpacity(dark, 0),
                    Material.systemBackdropOpacity, 1, tintAmount) : 1
                reducedTransparency: plate.reduce ? 1 : 0
                // Keep the analytic edge and its highlight in the same
                // texture. Supersample only small chrome, never the text.
                layer.enabled: plate.fineEdges
                layer.smooth: true
                layer.textureSize: Qt.size(Math.ceil(width * dpr * 2), Math.ceil(height * dpr * 2))
                onShaderStatusChanged: if (shaderStatus === ShaderEffect.Error) console.warn(shaderLog)
            }
        }
        // Software rendering and unavailable wallpapers keep the host palette.
        Rectangle {
            anchors.fill: parent
            visible: !plate.sourceOnly && !layerRoot.painted
            radius: plate.corner
            color: "transparent"
            border.width: 1
            border.color: plate.parent?.border?.color ?? "transparent"
        }
    }
}
