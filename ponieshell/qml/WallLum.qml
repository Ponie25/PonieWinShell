import QtQuick

Item {
    id: wl
    property string path: ""
    property real sw: 1920
    property real sh: 1080
    property real ratio: 16 / 9      // width / height of the wallpaper picture

    visible: (Look.adapt || Look.liquid) && path !== ""
    width: 2; height: 2
    clip: true
    // only to learn the shape of the picture (decoded small)
    Image {
        id: probe
        visible: false
        asynchronous: true
        cache: false
        sourceSize.width: 64
        source: wl.path !== "" ? wl.path : ""
        onStatusChanged: if (status === Image.Ready && implicitHeight > 0) { wl.ratio = implicitWidth / implicitHeight; cv.requestPaint() }
    }

    Canvas {
        id: cv
        width: Look.lumW
        height: Look.lumH
        opacity: 0.01
        renderTarget: Canvas.Image
        property string src: wl.path !== "" ? wl.path : ""
        property string loadedSrc: ""
        onSrcChanged: {
            Look.lumGrid = []
            if (loadedSrc !== "") unloadImage(loadedSrc)
            loadedSrc = src
            if (src !== "") loadImage(src)
        }
        Component.onCompleted: if (src !== "") { loadedSrc = src; loadImage(src) }
        onImageLoaded: requestPaint()
        onPaint: {
            if (src === "") return
            if (!isImageLoaded(src)) { loadImage(src); return }
            const c = getContext("2d")
            c.reset()
            const W = Look.lumW, H = Look.lumH
            // fill the screen like the wallpaper does: the picture covers it, the extra is cut off
            const sa = wl.sw / wl.sh, ra = wl.ratio
            // the grid is stretched to the screen, so measure the picture in screen shape:
            // wider than the screen: height fits, width is cut; taller: width fits, height is cut
            const dW = ra > sa ? W * ra / sa : W
            const dH = ra > sa ? H : H * sa / ra
            c.drawImage(src, (W - dW) / 2, (H - dH) / 2, dW, dH)
            const px = c.getImageData(0, 0, W, H).data
            const g = new Array(W * H)
            for (let i = 0; i < g.length; i++) g[i] = (0.2126 * px[i * 4] + 0.7152 * px[i * 4 + 1] + 0.0722 * px[i * 4 + 2]) / 255
            Look.lumGrid = g
            // V4.96: the whole wallpaper picture (a 4K one is 33 MB, 8K 130 MB) stayed in memory after this one
            // measurement; it is dropped now and loaded again only for the next one
            unloadImage(src)
        }
    }
}
