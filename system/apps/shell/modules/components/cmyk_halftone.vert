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
    float overlap;      // 0 = each pixel sees only its own cell's dot
    float gooeyness;    // 0 = separate dots, 1 = joined ink
    float gridNoise;    // random dot-centre jitter, in cells
    float softness;     // dot edge softness
    float contrast;     // source contrast before separation
    float strength;     // blend of the print over the plain fill
    float grainMixer;   // grain that erodes the dots
    float grainOverlay; // grain laid over the print
    float stock;        // 0 = dark print, 1 = light print, 2 = vivid
    vec4 gains;         // per-ink radius gain (C, M, Y, K)
    vec4 floods;        // per-ink flat radius addition (C, M, Y, K)
    vec4 inkC;
    vec4 inkM;
    vec4 inkY;
    vec4 inkK;
    vec4 paper;
    vec4 fill;          // panel fill, the ground of the printed image
    vec4 ink;           // panel text colour, used for the orbit rail
    vec4 accentA;
    vec4 accentB;
    float radius;       // corner radius of the host rectangle
} ubuf;

void main() {
    qt_TexCoord0 = qt_MultiTexCoord0;
    gl_Position = ubuf.qt_Matrix * qt_Vertex;
}
