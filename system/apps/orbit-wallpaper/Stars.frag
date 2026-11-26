#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float pulse;
    float offset;
};
layout(binding = 1) uniform sampler2D source;

// One parallax layer of resting stars. The map is drawn unscrolled and wraps
// horizontally; offset is the layer's whole-pixel scroll.
// Red: brightness. Green: twinkle rate (0 = steady). Blue: twinkle phase.
void main() {
    vec2 uv = vec2(fract(qt_TexCoord0.x - offset / 640.0), qt_TexCoord0.y);
    vec4 star = texture(source, uv);
    if (star.a < 0.5)
        discard;
    float brightness = star.r;
    if (star.g > 0.02)
        brightness *= 0.8 + 0.2 * cos(pulse * (0.55 + (star.g - 0.1) / 0.9 * 0.8)
                                      + star.b * 6.2831853);
    fragColor = vec4(vec3(brightness), 1.0) * qt_Opacity;
}
