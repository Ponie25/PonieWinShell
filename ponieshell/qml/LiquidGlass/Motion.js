.pragma library

// Critically damped unit step (WWDC23, Animate with springs). Normalize
// the finite interval so a page rests exactly at its final pixel.
var omega = 2 * Math.PI
var end = 1 - (1 + omega) * Math.exp(-omega)
function smooth(t) {
    if (t <= 0 || t >= 1) return t <= 0 ? 0 : 1
    var u = omega * t
    return (1 - (1 + u) * Math.exp(-u)) / end
}
function slope(t) { return omega * omega * t * Math.exp(-omega * t) / end }

// Piecewise Hermite interpolation for Qt animations on the render thread.
function spline() {
    var knots = [], stops = [0, 0.125, 0.25, 0.5, 1]
    for (var i = 0; i < stops.length - 1; ++i) {
        var a = stops[i], b = stops[i + 1], h = (b - a) / 3
        knots.push(a + h, smooth(a) + h * slope(a),
                   b - h, smooth(b) - h * slope(b), b, smooth(b))
    }
    return knots
}
var curve = spline()
