#version 440
// Halftone Press shell surface: a four-plate CMYK print of a soft panel image.
//
// The dot screen matches the Orbit wallpaper's halftone pass, which is
// adapted from Paper Shaders' halftone-cmyk.ts
// (https://github.com/paper-design/shaders, Apache License 2.0,
// Copyright Paper Design): grids in output pixels, a hash replaces the noise
// texture, and "gooeyness" blends the separate "dots" mask into the joined
// "ink" mask. The printed image is the panel fill with one accent glow and a
// thin orbit rail in the bottom-right corner, so text areas stay clean paper.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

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

vec2 gridOf(vec2 g, vec2 cs, float shift) {
    return mat2(cs.x, cs.y, -cs.y, cs.x) * g + shift;
}

vec2 pixelOf(vec2 cell, vec2 cs, float shift) {
    return mat2(cs.x, -cs.y, cs.y, cs.x) * (cell - shift) * ubuf.cellSize;
}

// Glow and rail geometry, shared by the image and its print mask.
float reachOf(vec2 s) { return clamp(max(s.x, s.y) * 0.3, 80.0, 220.0); }

// Signed distance to the host's rounded outline; negative inside.
float outlineDist(vec2 px) {
    vec2 half_ = ubuf.size * 0.5;
    float r = min(ubuf.radius, min(half_.x, half_.y));
    vec2 qd = abs(px - half_) - (half_ - r);
    return length(max(qd, 0.0)) + min(max(qd.x, qd.y), 0.0) - r;
}

// Border band: one soft round dot per screen cell, sized by how close the
// cell centre sits to the outline. Measured from the rounded outline, so the
// dots run unbroken round the corners, on the same screen as the print.
vec3 vivid(vec3 a) {
    float lo = min(min(a.r, a.g), a.b), hi = max(max(a.r, a.g), a.b);
    return hi - lo > 1e-3 ? (a - lo) / (hi - lo) : vec3(0.0, 0.3, 1.0);
}

float bandWidth() { return ubuf.cellSize * 2.6; }

float bandPlate(vec2 px, vec2 cs, float shift, float lead) {
    vec2 cell = gridOf(px / ubuf.cellSize, cs, shift);
    vec2 centre = floor(cell) + 0.5;
    float depth = -outlineDist(pixelOf(centre, cs, shift)) - 1.0;
    float w = bandWidth();
    float amount = 1.0 - smoothstep(0.0, w, depth + lead);
    float r = 0.44 * pow(amount, 1.0);
    float aa = fwidth(cell.x) + fwidth(cell.y);
    float edge = 0.06 + 0.22 * ubuf.softness + aa;
    return (1.0 - smoothstep(r - edge, r + edge, length(cell - centre))) * step(0.02, r);
}

float glowAt(vec2 px, out float d) {
    vec2 s = max(ubuf.size, vec2(1.0));
    d = length(px - s);
    return pow(1.0 - smoothstep(0.0, reachOf(s), d), 1.8);
}

float railAt(vec2 px, float d) {
    vec2 s = max(ubuf.size, vec2(1.0));
    float reach = reachOf(s);
    // An ellipse centred past the corner, about one dot cell wide.
    vec2 q = (px - s - vec2(reach * 0.10, reach * 0.18)) / vec2(reach * 1.05, reach * 0.62);
    float e = (length(q) - 1.0) * reach * 0.62;
    float line = 1.0 - smoothstep(0.0, ubuf.cellSize * 0.55, abs(e));
    return line * (1.0 - smoothstep(reach * 0.5, reach * 1.25, d));
}

// The panel image to print: plain fill, an accent glow rising from the
// bottom-right corner, and an orbit rail arcing through it.
vec3 scene(vec2 px) {
    float d;
    float glow = glowAt(px, d);
    float reach = reachOf(max(ubuf.size, vec2(1.0)));

    vec3 a = ubuf.accentA.rgb;
    vec3 b = ubuf.accentB.rgb;
    vec3 tone = mix(a, b, smoothstep(0.15, 0.9, d / reach));
    vec3 rail = mix(ubuf.ink.rgb, a, 0.35);
    // Stocks follow the wallpaper: vivid is a deep saturated field with a
    // complementary rail; light is pale paper with dark ink.
    float lo = min(min(a.r, a.g), a.b), hi = max(max(a.r, a.g), a.b);
    vec3 vivid = hi - lo > 1e-3 ? (a - lo) / (hi - lo) : vec3(0.0, 0.3, 1.0);
    if (ubuf.stock > 1.5) {
        tone = vivid * 0.6;
        rail = mix(vec3(1.0) - vivid, vec3(1.0), 0.35);
    } else if (ubuf.stock > 0.5) {
        tone = mix(tone, vec3(1.0), 0.7);
        rail = vec3(0.08);
    }
    vec3 col = mix(ubuf.fill.rgb, tone, glow * 0.45);
    return mix(col, rail, railAt(px, d) * 0.8);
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

void main() {
    vec2 px = qt_TexCoord0 * ubuf.size;
    // Grids start at the item origin, so a panel's screen never swims.
    vec2 g = px / ubuf.cellSize;
    bool sharp = ubuf.sampling > 0.5;
    float joined = sharp ? 1.0 : clamp(ubuf.gooeyness, 0.0, 1.0);
    float generalComp = .1 * ubuf.softness + .1 * ubuf.gridNoise
        + .1 * (1.0 - joined) * (1.5 - ubuf.softness);

    vec3 noise = vec3(0.0);
    if (ubuf.grainMixer > 0.0 || ubuf.grainOverlay > 0.0)
        noise = valueNoise3(px * 0.6);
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
                float ink = pow(mask, 1.2) * edge;
                if (ch == 0) { separateMask.x += dots * edge; joinedMask.x += ink; }
                else if (ch == 1) { separateMask.y += dots * edge; joinedMask.y += ink; }
                else if (ch == 2) { separateMask.z += dots * edge; joinedMask.z += ink; }
                else { separateMask.w += dots * edge; joinedMask.w += ink; }
            }
        }
    }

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
    vec3 col = mix(ubuf.paper.rgb, inks, shape);

    float overlay = pow(mix(noise.g, noise.b, .5), 1.3) * 2. - 1.;
    float overlayStrength = pow(ubuf.grainOverlay * abs(overlay), .8);
    col = mix(col, vec3(step(0., overlay)), .5 * overlayStrength);
    // Only the glow and rail are printed; the rest stays the plain fill, so
    // the dark ground has no paper showing between full-tone dots.
    float d;
    float glow = glowAt(px, d);
    float printed = smoothstep(0.01, 0.2, max(glow, railAt(px, d) * 0.6));
    // Corner texture stays faint and local; the border band carries the dots.
    col = mix(ubuf.fill.rgb, col, ubuf.strength * printed * 0.45);

    // Border dots: accent screen at 15 degrees, second accent at 75, laid
    // over the fill so the ground stays dark between them.
    vec3 tint = ubuf.stock > 1.5 ? max(vivid(ubuf.accentA.rgb), vec3(0.25))
              : ubuf.stock > 0.5 ? mix(ubuf.accentA.rgb, vec3(0.0), 0.35)
              : ubuf.accentA.rgb;
    vec3 tintB = ubuf.stock > 0.5 && ubuf.stock < 1.5 ? mix(ubuf.accentB.rgb, vec3(0.0), 0.35) : ubuf.accentB.rgb;
    float bandA = bandPlate(px, csC, shiftC, 0.0);
    float bandB = bandPlate(px, csM, shiftM, ubuf.cellSize * 0.9);
    col = mix(col, tintB, bandB * 0.55 * ubuf.strength);
    col = mix(col, tint, bandA * 0.9 * ubuf.strength);

    // The print is kept faint; the border band carries the visible dots.
    float edgeDist = outlineDist(px);
    float clip = 1.0 - smoothstep(-0.5, 0.5, edgeDist);
    fragColor = vec4(col, 1.0) * (clip * ubuf.qt_Opacity);
}
