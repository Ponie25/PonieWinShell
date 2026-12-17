#version 440
// qsb --qt6 -o WallpaperTransition.frag.qsb WallpaperTransition.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 viewport;
    float aspect;
    float amount;
};
layout(binding = 1) uniform sampler2D source;
void main() {
    vec2 p = qt_TexCoord0 - 0.5;
    float ratio = viewport.x / (viewport.y * aspect);
    vec2 uv = 0.5 + p * min(vec2(1.0), vec2(ratio, 1.0 / ratio));
    float edge = length(p * viewport) - amount * length(0.5 * viewport);
    float coverage = 1.0 - smoothstep(-0.5, 0.5, edge);
    fragColor = texture(source, uv) * (qt_Opacity * coverage);
}
