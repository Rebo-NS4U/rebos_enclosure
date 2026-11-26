#version 440
layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 qt_TexCoord0;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;          // item size in logical pixels
    float cellSize;     // grid pitch in pixels
    float sampling;     // 0 = dot centre, 1 = per pixel
    float overlap;      // 0 = dots clipped to their cell, 1 = dots may span neighbours
    float gooeyness;    // 0 = separate dots, 1 = strongly merged ink
    float gridNoise;    // random dot-centre jitter, in cells
    float softness;     // dot edge softness, 0 = hard pop-art edge
    float contrast;     // source contrast before separation
    float strength;     // blend of the print over the plain fill
    vec4 gains;         // per-ink radius gain (C, M, Y, K)
    vec4 floods;        // per-ink flat radius addition (C, M, Y, K)
    vec4 inkC;
    vec4 inkM;
    vec4 inkY;
    vec4 inkK;
    vec4 paper;
    vec4 fill;          // panel fill, the base of the source image
    vec4 accentA;
    vec4 accentB;
    vec4 accentC;
    float radius;       // corner radius of the host rectangle
} ubuf;

void main() {
    qt_TexCoord0 = qt_MultiTexCoord0;
    gl_Position = ubuf.qt_Matrix * qt_Vertex;
}
