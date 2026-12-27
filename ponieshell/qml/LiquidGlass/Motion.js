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
// Underdamped unit step with the WWDC23 bouncy preset. Keep the same
// normalized time as smooth(), and land exactly even after interruption.
var damping = 1 - 0.3
var frequency = omega * Math.sqrt(1 - damping * damping)
var decay = omega * damping
function response(t) {
    return 1 - Math.exp(-decay * t) *
        (Math.cos(frequency * t) + decay / frequency * Math.sin(frequency * t))
}
var springEnd = response(1)
function spring(t) {
    if (t <= 0 || t >= 1) return t <= 0 ? 0 : 1
    return response(t) / springEnd
}
function springSlope(t) {
    return omega * omega * Math.exp(-decay * t) * Math.sin(frequency * t) / (frequency * springEnd)
}
function spline(value, derivative) {
    var knots = [], stops = [0, 0.125, 0.25, 0.5, 1]
    for (var i = 0; i < stops.length - 1; ++i) {
        var a = stops[i], b = stops[i + 1], h = (b - a) / 3
        knots.push(a + h, value(a) + h * derivative(a),
                   b - h, value(b) - h * derivative(b), b, value(b))
    }
    return knots
}
var curve = spline(smooth, slope)
var springCurve = spline(spring, springSlope)
