#version 440
// Orbit wallpaper, halftone pass 1: decode Orbit's colour-coded scene
// (green = accent terrain, red = rails) into the palette image to print.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float lightStock;   // 1 = print the dark scene as ink on light paper
    float vividStock;   // 1 = print the sky as a saturated accent field
    vec4 ink;
    vec4 paper;
    vec4 signal;
    vec4 railAccent;
} ubuf;
layout(binding = 1) uniform sampler2D source;

// Orbit encodes accent terrain in green and rails in red; decode to palette.
vec3 decode(vec2 uv) {
    // uv.x < 0 asks for the empty-sky colour.
    vec3 seen = uv.x < 0.0 ? vec3(0.0) : texture(source, uv).rgb;
    float tone = dot(seen, vec3(0.2126, 0.7152, 0.0722));
    // Light stock: the empty sky stays blank paper and the scene's light
    // marks become ink, like a print of a negative. Accents keep their hue.
    vec3 ground = mix(ubuf.paper.rgb, vec3(1.0), ubuf.lightStock);
    vec3 marks = mix(ubuf.ink.rgb, vec3(0.08), ubuf.lightStock);
    vec3 signal = ubuf.signal.rgb;
    vec3 rail = ubuf.railAccent.rgb;
    // Vivid stock: a fully saturated accent sky, bright marks left as bare
    // paper, and accent details in the complementary hue (yellow on blue).
    vec3 a = ubuf.railAccent.rgb;
    float lo = min(min(a.r, a.g), a.b), hi = max(max(a.r, a.g), a.b);
    vec3 vivid = hi - lo > 1e-3 ? (a - lo) / (hi - lo) : vec3(0.0, 0.3, 1.0);
    // A deep sky puts a regular black dot grid over solid colour.
    ground = mix(ground, vivid * 0.6, ubuf.vividStock);
    marks = mix(marks, vec3(1.0), ubuf.vividStock);
    vec3 subject = mix(vec3(1.0) - vivid, vec3(1.0), 0.35);
    signal = mix(signal, subject, ubuf.vividStock);
    rail = mix(rail, subject, ubuf.vividStock);
    vec3 col = mix(ground, marks, tone);
    if (seen.g - max(seen.r, seen.b) > 0.08)
        col = mix(ground, signal, clamp(tone * 1.6, 0.0, 1.0));
    float redBias = seen.r - max(seen.g, seen.b);
    if (redBias > 0.08 && redBias <= 0.3 && seen.g > 0.45)
        col = rail;
    if (redBias > 0.3)
        col = signal;
    return col;
}

// Planets in print mode carry true colour, marked by a partial alpha
// (Planet.frag printMarker). The sky is opaque, so everything else
// (including anti-aliased lines) ends up with alpha 1.
const float printMarker = 0.5;

void main() {
    vec4 texel = texture(source, qt_TexCoord0);
    vec3 col = decode(qt_TexCoord0);
    float planetWeight = 0.0;
    if (texel.a > 0.02 && texel.a < 0.97) {
        vec3 planet = texel.rgb / texel.a;
        planetWeight = clamp(texel.a / printMarker, 0.0, 1.0);
        col = mix(decode(vec2(-1.0)), planet, planetWeight);
    }
    // Alpha carries the planet weight to the halftone pass (blending is off),
    // which samples planets with finer tone detail than the thin lines.
    fragColor = vec4(col, planetWeight);
}
