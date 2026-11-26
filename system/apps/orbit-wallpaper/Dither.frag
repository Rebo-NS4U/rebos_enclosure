#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec4 ink;
    vec4 paper;
    vec4 signal;
    vec4 railAccent;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 cell = floor(qt_TexCoord0 * size);
    vec3 seen = texture(source, (cell + 0.5) / size).rgb;
    float order = fract(dot(cell, vec2(0.7548776865, 0.569840312)));
    float tone = dot(seen, vec3(0.2126, 0.7152, 0.0722));
    vec4 pigment = ink;
    // Green encodes accent terrain. Its luminance includes the globe's lighting.
    if (seen.g - max(seen.r, seen.b) > 0.08)
        pigment = signal;
    vec4 color = tone > order ? pigment : paper;
    float redBias = seen.r - max(seen.g, seen.b);
    // Replace only the rail pixels kept by the dither with the configured accent.
    if (redBias > 0.08 && redBias <= 0.3 && seen.g > 0.45 && tone > order)
        color = railAccent;
    if (redBias > 0.3)
        color = signal;
    fragColor = color * qt_Opacity;
}
