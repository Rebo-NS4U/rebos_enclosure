#version 440
// Orbit-style window ring: a thin rounded-rect stroke centered on the ring
// path, anti-aliased with smoothstep like the wallpaper's Ring.frag, plus a
// faint inner echo ring for the focused window. No gradients; the color and
// opacity come from QML (Colors.primary / the Orbit accent).
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 ringColor;
    vec2 itemSize;
    vec2 ringSize;
    float stroke;
    float cornerRadius;
    float innerAlpha;
    float innerInset;
    float innerStroke;
};

float roundedBoxDistance(vec2 point, vec2 halfSize, float radius) {
    vec2 quarter = abs(point) - halfSize + vec2(radius);
    return length(max(quarter, 0.0)) + min(max(quarter.x, quarter.y), 0.0) - radius;
}

void main() {
    vec2 position = qt_TexCoord0 * itemSize - itemSize * 0.5;
    vec2 halfSize = ringSize * 0.5;
    float outer = abs(roundedBoxDistance(position, halfSize, cornerRadius));
    float alpha = (1.0 - smoothstep(stroke * 0.5 - 0.5, stroke * 0.5 + 0.5, outer)) * ringColor.a;
    if (innerAlpha > 0.0) {
        float inner = abs(roundedBoxDistance(position, halfSize - vec2(innerInset),
                                            max(cornerRadius - innerInset, 0.0)));
        alpha += (1.0 - smoothstep(innerStroke * 0.5 - 0.5, innerStroke * 0.5 + 0.5, inner))
                 * innerAlpha;
    }
    fragColor = vec4(ringColor.rgb * alpha, alpha) * qt_Opacity;
}
