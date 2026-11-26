#version 440
// Orbit wallpaper, halftone pass 2: four-plate CMYK print halftone of the
// decoded scene (see Decode.frag).
//
// Adapted from Paper Shaders' halftone-cmyk.ts
// (https://github.com/paper-design/shaders, Apache License 2.0,
// Copyright Paper Design). Modified for Orbit: the source is Orbit's
// colour-coded scene decoded into its palette, grids are in output pixels,
// a hash replaces the noise texture, and "gooeyness" blends the separate
// "dots" mask into the joined "ink" mask instead of a fixed type switch.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;          // output size in pixels
    float cellSize;     // grid pitch in pixels
    float sampling;     // 0 = dot centre, 1 = per pixel ("sharp")
    float overlap;      // 0 = each pixel sees only its own cell's dot
    float gooeyness;    // 0 = separate dots, 1 = joined ink
    float softness;
    float contrast;
    float gridNoise;
    float grainMixer;
    float grainOverlay;
    float grainSize;
    float toneLod;      // mip level of the decoded image (tone smoothing)
    vec4 gains;         // C, M, Y, K
    vec4 floods;        // C, M, Y, K
    vec4 inkC;
    vec4 inkM;
    vec4 inkY;
    vec4 inkK;
    vec4 printPaper;
} ubuf;
layout(binding = 1) uniform sampler2D source;

const float shiftC = -.5;
const float shiftM = -.25;
const float shiftY = .2;
const float shiftK = 0.;
const vec2 csC = vec2(0.9659258, 0.2588190);   // 15 degrees
const vec2 csM = vec2(0.2588190, 0.9659258);   // 75 degrees
const vec2 csY = vec2(1.0, 0.0);               //  0 degrees
const vec2 csK = vec2(0.7071068, 0.7071068);   // 45 degrees

vec3 hash23(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.3183099, 0.3678794, 0.3141592)) + 0.1;
    p3 += dot(p3, p3.yzx + 19.19);
    return fract(vec3(p3.x * p3.y, p3.y * p3.z, p3.z * p3.x));
}

vec3 valueNoise3(vec2 st) {
    vec2 i = floor(st);
    vec2 f = fract(st);
    vec3 a = hash23(i);
    vec3 b = hash23(i + vec2(1.0, 0.0));
    vec3 c = hash23(i + vec2(0.0, 1.0));
    vec3 d = hash23(i + vec2(1.0, 1.0));
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// The decoded palette image is mipmapped; sampling near one dot cell turns
// Orbit's thin lines into continuous tone, like a photograph.
vec3 scene(vec2 px) {
    vec2 uv = clamp(px / max(ubuf.size, vec2(1.0)), 0.0, 1.0);
    vec4 soft = textureLod(source, uv, ubuf.toneLod);
    // Planets (weighted in alpha by Decode.frag) keep more surface detail;
    // the finer sample's own weight keeps their outline round.
    vec4 fine = textureLod(source, uv, ubuf.toneLod * 0.4);
    return mix(soft.rgb, fine.rgb, smoothstep(0.1, 0.6, fine.a));
}

// C, M, Y relative to the brightest channel; K = 1 - max (Paper's extractors).
vec4 separate(vec3 rgb) {
    vec3 c = clamp((rgb - 0.5) * ubuf.contrast + 0.5, 0.0, 1.0);
    float m = max(max(c.r, c.g), c.b);
    vec3 cmy = m > 1e-5 ? (vec3(m) - c) / m : vec3(0.0);
    return vec4(cmy, 1.0 - m);
}

float pick(vec4 v, int i) {
    return i == 0 ? v.x : i == 1 ? v.y : i == 2 ? v.z : v.w;
}

vec2 gridOf(vec2 g, vec2 cs, float shift) {
    return mat2(cs.x, cs.y, -cs.y, cs.x) * g + shift;
}

vec2 pixelOf(vec2 cell, vec2 cs, float shift) {
    return mat2(cs.x, -cs.y, cs.y, cs.x) * (cell - shift) * ubuf.cellSize + ubuf.size * 0.5;
}

void main() {
    vec2 px = qt_TexCoord0 * ubuf.size;
    vec2 g = (px - ubuf.size * 0.5) / ubuf.cellSize;
    bool sharp = ubuf.sampling > 0.5;
    float joined = sharp ? 1.0 : clamp(ubuf.gooeyness, 0.0, 1.0);
    // Paper adds extra radius for the separate "dots" type.
    float generalComp = .1 * ubuf.softness + .1 * ubuf.gridNoise
        + .1 * (1.0 - joined) * (1.5 - ubuf.softness);

    vec3 noise = vec3(0.0);
    if (ubuf.grainMixer > 0.0 || ubuf.grainOverlay > 0.0) {
        float cells = mix(2000.0, 200.0, ubuf.grainSize);
        noise = valueNoise3(px / ubuf.size.y * cells);
    }
    float grain = smoothstep(.55, 1., noise.r) * ubuf.grainMixer;

    vec4 pixelInk = separate(scene(px));
    vec4 separateMask = vec4(0.0);
    vec4 joinedMask = vec4(0.0);
    int reach = ubuf.overlap > 0.5 ? 1 : 0;

    for (int ch = 0; ch < 4; ++ch) {
        vec2 cs = ch == 0 ? csC : ch == 1 ? csM : ch == 2 ? csY : csK;
        float shift = ch == 0 ? shiftC : ch == 1 ? shiftM : ch == 2 ? shiftY : shiftK;
        vec2 p = gridOf(g, cs, shift);
        for (int dy = -1; dy <= 1; ++dy) {
            for (int dx = -1; dx <= 1; ++dx) {
                if (abs(dx) > reach || abs(dy) > reach) continue;
                vec2 centre = floor(p) + .5 + vec2(float(dx), float(dy));
                centre += (hash23(centre + float(ch) * 50.).xy - .5) * ubuf.gridNoise;
                float amount = sharp ? pick(pixelInk, ch)
                                     : pick(separate(scene(pixelOf(centre, cs, shift))), ch);
                float radius = amount * (1. + generalComp);
                radius += .15 + pick(ubuf.gains, ch) * radius;
                radius = max(0., radius);
                radius += pick(ubuf.floods, ch);
                radius *= 1. - grain;
                float dist = length(p - centre);
                float mask = 1. - smoothstep(0., radius, dist);
                float edge = mix(1., mix(.5, 1., 1.5 * radius), ubuf.softness);
                float dots = smoothstep(.5 - .5 * ubuf.softness, .51 + .49 * ubuf.softness, mask);
                if (ch == 0) { separateMask.x += dots * edge; joinedMask.x += pow(mask, 1.2) * edge; }
                else if (ch == 1) { separateMask.y += dots * edge; joinedMask.y += pow(mask, 1.2) * edge; }
                else if (ch == 2) { separateMask.z += dots * edge; joinedMask.z += pow(mask, 1.2) * edge; }
                else { separateMask.w += dots * edge; joinedMask.w += pow(mask, 1.2) * edge; }
            }
        }
    }

    // Joined ink: summed neighbour fields cut at 0.5 (Paper's "ink"/"sharp").
    float th = .5;
    float sLeft = th * ubuf.softness;
    float sRight = (1. - th) * ubuf.softness + .01;
    vec4 aa = fwidth(joinedMask);
    vec4 inkMask = smoothstep(vec4(th - sLeft) - aa, vec4(th + sRight), joinedMask);
    vec4 cov = clamp(mix(separateMask, inkMask, joined), 0.0, 1.0);
    cov *= vec4(ubuf.inkC.a, ubuf.inkM.a, ubuf.inkY.a, ubuf.inkK.a);

    vec3 inks = vec3(1.0);
    inks *= mix(vec3(1.0), ubuf.inkK.rgb, cov.w);
    inks *= mix(vec3(1.0), ubuf.inkC.rgb, cov.x);
    inks *= mix(vec3(1.0), ubuf.inkM.rgb, cov.y);
    inks *= mix(vec3(1.0), ubuf.inkY.rgb, cov.z);
    float shape = clamp(max(max(cov.x, cov.y), max(cov.z, cov.w)), 0., 1.);
    vec3 color = mix(ubuf.printPaper.rgb, inks, shape);

    float overlay = pow(mix(noise.g, noise.b, .5), 1.3) * 2. - 1.;
    float overlayStrength = pow(ubuf.grainOverlay * abs(overlay), .8);
    color = mix(color, vec3(step(0., overlay)), .5 * overlayStrength);

    fragColor = vec4(color, 1.0) * ubuf.qt_Opacity;
}
