#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 radii;
    float stroke;
};

void main() {
    vec2 pos = (2.0 * qt_TexCoord0 - 1.0) * (radii + 2.0);
    vec2 unit = pos / radii;
    float radial = length(unit);
    float distance = abs(radial - 1.0) / max(length(unit / radii) / max(radial, 0.00001), 0.00001);
    float alpha = 1.0 - smoothstep(stroke * 0.5 - 0.5, stroke * 0.5 + 0.5, distance);
    // The canvas gradient crosses the ellipse along its bounding-box diagonal.
    float along = clamp(0.5 + dot(pos, radii) / (2.0 * dot(radii, radii)), 0.0, 1.0);
    float red = along < 0.55 ? mix(1.0, 0.8667, along / 0.55)
                            : mix(0.8667, 0.6667, (along - 0.55) / 0.45);
    fragColor = vec4(red, 0.0, 0.0, 1.0) * alpha * qt_Opacity;
}
