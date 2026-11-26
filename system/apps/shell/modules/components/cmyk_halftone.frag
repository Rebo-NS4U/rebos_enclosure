#version 440
// Four-plate CMYK print halftone. Each ink has its own rotated dot grid.
// Dots are sized from the CMYK separation of a soft procedural palette image,
// sampled either at each dot centre or at every pixel, and composited
// subtractively over the paper colour.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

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

float hash(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

vec3 source(vec2 px) {
    vec2 uv = px / max(ubuf.size, vec2(1.0));
    float aspect = ubuf.size.x / max(ubuf.size.y, 1.0);
    vec2 q = vec2(uv.x * aspect, uv.y);
    vec3 col = ubuf.fill.rgb;
    // Three soft palette blooms give the separation real tonal range.
    float a = 1.0 - smoothstep(0.0, 0.85, length(q - vec2(0.12 * aspect, 0.15)));
    float b = 1.0 - smoothstep(0.0, 0.75, length(q - vec2(0.88 * aspect, 0.35)));
    float c = 1.0 - smoothstep(0.0, 0.70, length(q - vec2(0.45 * aspect, 1.05)));
    col = mix(col, ubuf.accentA.rgb, a * 0.85);
    col = mix(col, ubuf.accentB.rgb, b * 0.70);
    col = mix(col, ubuf.accentC.rgb, c * 0.60);
    col = (col - 0.5) * ubuf.contrast + 0.5;
    return clamp(col, 0.0, 1.0);
}

vec4 separate(vec3 rgb) {
    float k = 1.0 - max(rgb.r, max(rgb.g, rgb.b));
    float inv = 1.0 / max(1.0 - k, 1e-4);
    return vec4((1.0 - rgb.r - k) * inv, (1.0 - rgb.g - k) * inv, (1.0 - rgb.b - k) * inv, k);
}

float pick(vec4 v, int i) {
    return i == 0 ? v.x : i == 1 ? v.y : i == 2 ? v.z : v.w;
}

// Polynomial smooth minimum: merges neighbouring dot fields into ink blobs.
float smin(float a, float b, float k) {
    if (k <= 0.0) return min(a, b);
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float plate(vec2 px, int ch, float angle, vec4 pixelInk) {
    float s = sin(angle), c = cos(angle);
    mat2 rot = mat2(c, -s, s, c);      // screen -> grid
    mat2 back = mat2(c, s, -s, c);     // grid -> screen
    vec2 p = rot * px / ubuf.cellSize;
    vec2 cell = floor(p);
    int reach = ubuf.overlap > 0.5 ? 1 : 0;
    float field = 1e5;
    float seed = float(ch) * 17.0;
    for (int j = -1; j <= 1; ++j) {
        for (int i = -1; i <= 1; ++i) {
            if (abs(i) > reach || abs(j) > reach) continue;
            vec2 id = cell + vec2(float(i), float(j));
            vec2 jitter = (vec2(hash(id + seed), hash(id + seed + 7.1)) - 0.5) * ubuf.gridNoise;
            vec2 centre = id + 0.5 + jitter;
            float v = ubuf.sampling > 0.5
                ? pick(pixelInk, ch)
                : pick(separate(source(back * centre * ubuf.cellSize)), ch);
            v = v * (1.0 + pick(ubuf.gains, ch)) + pick(ubuf.floods, ch);
            // Area-true radius: full tone covers the whole cell (r = 1/sqrt 2).
            float r = sqrt(clamp(v, 0.0, 2.0)) * 0.7071;
            float d = length(p - centre) - r;
            if (reach == 0) d = max(d, max(abs(p.x - id.x - 0.5), abs(p.y - id.y - 0.5)) - 0.5);
            field = smin(field, d, ubuf.gooeyness * 0.45);
        }
    }
    float aa = 0.75 / ubuf.cellSize;
    float soft = ubuf.softness * 0.5;
    return 1.0 - smoothstep(-aa - soft, aa, field);
}

void main() {
    vec2 px = qt_TexCoord0 * ubuf.size;
    vec4 pixelInk = separate(source(px));
    // Traditional screen angles: C 15, M 75, Y 0, K 45 degrees.
    float cC = plate(px, 0, radians(15.0), pixelInk);
    float cM = plate(px, 1, radians(75.0), pixelInk);
    float cY = plate(px, 2, radians(0.0), pixelInk);
    float cK = plate(px, 3, radians(45.0), pixelInk);
    vec3 col = ubuf.paper.rgb;
    col *= mix(vec3(1.0), ubuf.inkY.rgb, cY * ubuf.inkY.a);
    col *= mix(vec3(1.0), ubuf.inkM.rgb, cM * ubuf.inkM.a);
    col *= mix(vec3(1.0), ubuf.inkC.rgb, cC * ubuf.inkC.a);
    col *= mix(vec3(1.0), ubuf.inkK.rgb, cK * ubuf.inkK.a);
    col = mix(ubuf.fill.rgb, col, ubuf.strength);
    // Clip to the host's rounded corners.
    vec2 half_ = ubuf.size * 0.5;
    float r = min(ubuf.radius, min(half_.x, half_.y));
    vec2 q = abs(px - half_) - (half_ - r);
    float edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    float mask = 1.0 - smoothstep(-0.5, 0.5, edge);
    fragColor = vec4(col, 1.0) * (mask * ubuf.qt_Opacity);
}
