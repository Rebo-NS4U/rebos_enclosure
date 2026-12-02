#version 440
#extension GL_GOOGLE_include_directive : require
#include "dither_pattern.glsl"
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float cellSize;
    float band;
    vec4 edgeColor;
} ubuf;
// Ordered-dither falloff: solid at the frame's outer pixels, dissolving
// inward to the transparent sidebar, like the Orbit wallpaper's fade.
void main() {
    vec2 pixel = qt_TexCoord0 * ubuf.size;
    float d = min(min(pixel.x, ubuf.size.x - pixel.x), min(pixel.y, ubuf.size.y - pixel.y));
    float density = 1.0 - clamp(d / max(ubuf.band, 1.0), 0.0, 1.0);
    density *= density;
    ivec2 p = ivec2(mod(floor(pixel / max(ubuf.cellSize, 0.5)), 4.0));
    const float bayer[16] = float[16](0,8,2,10,12,4,14,6,3,11,1,9,15,7,13,5);
    float mask = step((bayer[p.y * 4 + p.x] + 0.5) / 16.0, density);
    float alpha = mask * ubuf.edgeColor.a * ubuf.qt_Opacity;
    fragColor = vec4(ubuf.edgeColor.rgb * alpha, alpha);
}
