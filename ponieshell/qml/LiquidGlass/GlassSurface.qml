// Apache-2.0. A rounded piece of Liquid Glass with children on top. It refracts `backdrop` live, every
// frame: a ShaderEffectSource renders the part of the backdrop under the glass, and GlassEffect runs the
// production material over it. Put it over the backdrop (siblings in the same parent, say), never inside it.
import QtQuick
import "material.js" as Material

Item {
    id: root

    /** The item the glass refracts: the page, a ListView, an Image. Keep the glass outside it. */
    property Item backdrop
    /** What the glass sees where the backdrop is transparent (a ListView's empty margins, say): the
        window's colour, usually. The material needs an opaque backdrop. */
    property color backdropColor: "white"
    /** Corner radius, logical pixels. */
    property real radius: 20
    /** The dark material. */
    property bool dark: false
    /** 0 to 100. */
    property real tintAmount: 50
    property real fillAlpha: 1
    property bool clearLens: false
    onClearLensChanged: updateUniforms()
    /** Toward the light (y up is negative); Qt.point(0, -1) is iOS 27's measured overhead light. */
    property point light: Qt.point(0, -1)
    /** [r, g, b, a] in sRGB 0..1 replacing the tint colour and opacity, or null. */
    property var tint: null
    /** 0 to 1: glass materializes in and out rather than fading. */
    property real materialize: 1
    /** 0 to 1, the accessibility settings. */
    property real reducedTransparency: 0
    property real increasedContrast: 0
    /** Re-map the glass onto the backdrop every frame, for glass or a backdrop that moves without
        changing its geometry properties (inside an animated parent, say). A backdrop that scrolls its
        own content, like a ListView, needs none of this: the glass stays where it is over it. */
    property bool followsMovement: false
    // PonieShell feeds the port's existing measured pressure response. Pointer
    // coordinates are local logical pixels; the shader takes device pixels.
    property real windowAlpha: 1
    onWindowAlphaChanged: updateUniforms()
    property bool hostBackdrop: false
    onHostBackdropChanged: updateUniforms()
    property string materialRole: "regular"
    onMaterialRoleChanged: updateUniforms()
    property point contact: Qt.point(width / 2, height / 2)
    property real pressure: 0
    /** Children are drawn on top of the glass. */
    default property alias content: contentItem.data
    /** The shader's status (ShaderEffect.Compiled 0, Uncompiled 1, Error 2) and its log, for diagnostics.
        An int, so hosts that cannot convert the enum (PySide) can read it. */
    readonly property int shaderStatus: effect.status
    readonly property string shaderLog: effect.log

    // Two device pixels around the glass for the outer contour, as in every port.
    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
    readonly property real padUnits: 2 / dpr

    function updateSourceRect() {
        if (!backdrop) return
        const r = backdrop.mapFromItem(root, -padUnits, -padUnits, width + 2 * padUnits, height + 2 * padUnits)
        if (r.x !== backdropTexture.sourceRect.x || r.y !== backdropTexture.sourceRect.y ||
                r.width !== backdropTexture.sourceRect.width || r.height !== backdropTexture.sourceRect.height)
            backdropTexture.sourceRect = r
    }

    // PonieShell modification: apply changes synchronously once constructed.
    // A short-lived popup can unload its Loader before Qt.callLater executes.
    property bool effectReady: false
    function updateUniforms() {
        if (!effectReady) return
        if (width <= 0 || height <= 0) return
        const values = Material.uniforms({
            radius: radius, dark: dark, tintAmount: tintAmount, light: [light.x, light.y], tint: tint,
            materialize: materialize, reducedTransparency: reducedTransparency, increasedContrast: increasedContrast,
        }, width * dpr, height * dpr, dpr)
        values.uBase = [backdropColor.r, backdropColor.g, backdropColor.b]
        applyRole(values)
        if (hostBackdrop && !reducedTransparency && (!tint || clearLens)) {
            // DWM supplies the background term of mix(bg, tint, a) + lift.
            // The Qt layer needs the straight tint (tint + lift/a), since
            // its opacity is applied by the window compositor. A transparent
            // source selects uBase in backdropAt(). Keep the analytic rim.
            const a = values.uTint[3]
            // Reserve headroom for the directional rim on a light host.
            if (clearLens && tint) {
                // Use the explicit palette instead of the automatic wallpaper tone.
                values.uLift = [0]
            } else if (clearLens && dark && materialRole === "control") {
                const tone = Material.controlTone(true, tintAmount)
                values.uTint = [tone, tone, tone, a]
                const lift = values.uLift[0]
                values.uLift = [Material.nodes3(0, lift, lift, tintAmount)]
            } else if (clearLens && !dark) {
                const grey = Material.controlTone(false, tintAmount)
                values.uTint = [grey, grey, grey, a]
                values.uLift = [0]
            }
            values.uBase = values.uTint.slice(0, 3)
            if (a > 0 && (materialRole !== "tile" || clearLens)) values.uLift = [values.uLift[0] / a]
            // No spatial detail in the tint. DWM already blurs the real scene.
            values.uBlur = [0]
            values.uWideKernel = [0]
            values.uWideStrip = [0]
            values.uDetailCross = [0]
            values.uFineShare = [1]
        }
        delete values.uTouch
        effect.setUniforms(values)
    }

    // PonieShell adaptation of GlassStyle.kt and GlassMaterial.kt at
    // shayann07/liquidglass 448acca. The final coverage is set independently.
    // Always reset role-specific uniforms, including after Reduce Transparency.
    function applyRole(v) {
        v.uOuterContour = [0, 0]
        if (reducedTransparency || (tint && !clearLens)) return
        const role = materialRole
        if (role === "tile" || role === "control") {
            v.uBevel = [(clearLens ? 2 : 1.25) * dpr]
            v.uBevelPeak = [0.3]
            v.uSpecular = [0.3]
            v.uSpecularPow = [4]
            v.uCounterLight = [clearLens && role !== "control" ? 0.35 : 1]
            v.uEdgeLight = [1.5]
            // No extra outside stroke. A tile can sit over an unrelated
            // light window, where an opaque contour becomes a black ring.
            // Clear uses the measured light/dark transfer directly. The
            // folded opaque backdrop was designed for the Regular tile.
            if (!dark || clearLens) return
            // The original dark tile sits on a systemBackdrop. Fold the
            // two linear colour transfers together to avoid a second lens.
            // Cap the estimated grey ramp for #FAFBFF labels (WCAG AA,
            // 4.5:1). Keep the measured transfer when it already fits.
            const maxL = (0.965 + 0.05) / 4.5 - 0.05
            const ceiling = 1.055 * Math.pow(maxL, 1 / 2.4) - 0.055
            const peak = Math.max(0, (tintAmount - 50) / 50)
            const tileGain = 1 - 0.097
            const lift = (10.23 * tileGain + 51.1) / 255
            // Budget for the unfiltered light that a real white window
            // contributes through the remaining alpha. Preserve the ratio
            // of lift to gain, without forcing the user's opacity back up.
            const baseGain = 1 - Material.systemBackdropOpacity
            const room = windowAlpha > 0 ? (ceiling - (1 - windowAlpha)) / windowAlpha : 0
            const transfer = Math.min(1, Math.max((10.23 / 255) / lift,
                room / (lift + peak * baseGain * tileGain)))
            const gain = baseGain * transfer
            v.uTint = [0, 0, 0, 1 - gain * tileGain]
            v.uLift = [lift * transfer]
            v.uChromaGain = [1.58 * gain, 1.58 * gain, 1.58 * gain]
            v.uChromaSlope = [0, 0, 0]
            v.uChromaWeight = [1]
            v.uToneCurve = [0]
            v.uDetailLift = [0]
            v.uFineShare = [1]
            v.uWideKernel = [0]
            v.uWideStrip = [0]
            v.uBlur = [0]
        } else if (role === "dock") {
            v.uBevel = [dpr]
            v.uSpecular = [0.12]
            v.uCounterLight = [1]
            v.uEdgeLight = [1.2]
            v.uTint = [0, 0, 0, 0.15]
            v.uLift = [13 / 255]
            v.uChromaWeight = [0]
            v.uToneCurve = [0]
            v.uDetailLift = [0]
            v.uFineShare = [1]
            v.uWideKernel = [0]
            v.uWideStrip = [0]
            v.uBlur = [2 * dpr]
            v.uDetailCross = [0]
        } else if (role === "menu" || role === "sheet") {
            const sheet = role === "sheet"
            const a = sheet ? (dark ? 0.7164 : 0.5664) : (dark ? 0.7047 : 0.5143)
            const white = dark ? 0 : 1
            v.uTint = [white, white, white, a]
            v.uLift = [(sheet ? (dark ? 54.10 : 0.64) : (dark ? 53.14 : 3.91)) / 255]
            v.uToneCurve = [(sheet ? (dark ? 96.21 : 32.72) : (dark ? 95.22 : 35.25)) / 255]
            v.uWideKernel = [(sheet ? (dark ? 7.17 : 8.67) : (dark ? 8.17 : 11.8)) * dpr]
            v.uFineShare = [0]
            v.uDetailLift = [0]
            v.uChromaWeight = [0]
        }
    }

    ShaderEffectSource {
        id: backdropTexture
        sourceItem: root.backdrop
        live: true
        hideSource: false
        visible: false
        smooth: true
        textureSize: root.hostBackdrop ? Qt.size(1, 1)
                     : Qt.size(Math.ceil(effect.width * root.dpr), Math.ceil(effect.height * root.dpr))
    }

    GlassEffect {
        id: effect
        uGlassFill: root.fillAlpha
        readonly property var gate: root.clearLens && !root.reducedTransparency
            ? Material.gateLook(root.materialRole, root.dark, root.tintAmount / 100, root.dpr) : null
        uGateLight: gate ? Qt.vector4d(gate.light[0], gate.light[1], gate.light[2], gate.light[3]) : Qt.vector4d(0,0,0,0)
        uGateLens: gate ? Qt.vector4d(gate.lens[0], gate.lens[1], gate.lens[2], gate.lens[3]) : Qt.vector4d(0,0,0,0)
        uGateEdge: gate ? Qt.vector4d(gate.edge[0], gate.edge[1], gate.edge[2],
                      (root.hostBackdrop ? 1 : -1) * (root.tint ? 2 : 1)) : Qt.vector4d(0,0,0,0)
        // Use the existing shader's light-side step and inner bevel.
        uEdgeShadow: root.clearLens && !root.dark && root.materialRole !== "control" ? 0.12 : 0
        uInnerShadow: root.clearLens && !root.dark && root.materialRole !== "control" ? 0.12 : 0
        uTouch: Qt.point(root.contact.x * root.dpr, root.contact.y * root.dpr)
        uTouchAmt: root.pressure
        x: -root.padUnits
        y: -root.padUnits
        width: root.width + 2 * root.padUnits
        height: root.height + 2 * root.padUnits
        source: backdropTexture
        field: backdropTexture   // the shape is analytic; the field is bound but unread
        uLayerSize: Qt.point(width * root.dpr, height * root.dpr)
    }

    Item {
        id: contentItem
        anchors.fill: parent
    }

    FrameAnimation {
        running: root.followsMovement && root.visible && root.backdrop !== null
        onTriggered: root.updateSourceRect()
    }
    onXChanged: updateSourceRect()
    onYChanged: updateSourceRect()
    Connections {
        target: root.backdrop
        ignoreUnknownSignals: true
        function onXChanged() { root.updateSourceRect() }
        function onYChanged() { root.updateSourceRect() }
        function onWidthChanged() { root.updateSourceRect() }
        function onHeightChanged() { root.updateSourceRect() }
    }

    onWidthChanged: { updateUniforms(); updateSourceRect() }
    onHeightChanged: { updateUniforms(); updateSourceRect() }
    onRadiusChanged: updateUniforms()
    onDarkChanged: updateUniforms()
    onTintAmountChanged: updateUniforms()
    onLightChanged: updateUniforms()
    onTintChanged: updateUniforms()
    onMaterializeChanged: updateUniforms()
    onReducedTransparencyChanged: updateUniforms()
    onIncreasedContrastChanged: updateUniforms()
    onBackdropColorChanged: updateUniforms()
    onDprChanged: updateUniforms()
    onBackdropChanged: updateSourceRect()
    Component.onCompleted: { effectReady = true; updateUniforms(); updateSourceRect() }
}
