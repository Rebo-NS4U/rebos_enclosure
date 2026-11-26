#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float family;
    float spin;
    float bearing;
    float highlight;
    float printMode;    // 1 = CMYK halftone mode: true colour, smooth shading
    vec4 accent;        // selected accent; print palettes are toned onto it
};

const float pi = 3.14159265;

// Halftone mode marks true-colour planet pixels with this alpha so the decode
// pass can tell them from Orbit's colour-coded scene.
const float printMarker = 0.5;

// Per-family print palettes: shadow, mid, light, accent.
vec3 paletteColor(int kind, int stop) {
    const vec3 p[36] = vec3[36](
        vec3(0.23, 0.12, 0.17), vec3(0.78, 0.33, 0.24), vec3(0.96, 0.85, 0.66), vec3(1.00, 0.72, 0.01), // lava rock
        vec3(0.29, 0.17, 0.11), vec3(0.82, 0.55, 0.29), vec3(0.97, 0.90, 0.77), vec3(0.90, 0.22, 0.27), // gas giant
        vec3(0.06, 0.16, 0.26), vec3(0.24, 0.56, 0.82), vec3(0.84, 0.94, 1.00), vec3(0.49, 0.95, 1.00), // ice
        vec3(0.04, 0.24, 0.36), vec3(0.16, 0.62, 0.56), vec3(0.91, 0.96, 0.86), vec3(0.42, 0.60, 0.31), // ocean world
        vec3(0.17, 0.17, 0.20), vec3(0.55, 0.55, 0.60), vec3(0.93, 0.93, 0.95), vec3(0.75, 0.75, 0.80), // cratered moon
        vec3(0.36, 0.24, 0.18), vec3(0.88, 0.72, 0.45), vec3(1.00, 0.95, 0.84), vec3(0.75, 0.52, 0.10), // ringed gold
        vec3(0.42, 0.18, 0.07), vec3(0.88, 0.48, 0.18), vec3(1.00, 0.89, 0.69), vec3(0.95, 0.65, 0.30), // desert dunes
        vec3(0.11, 0.12, 0.23), vec3(0.37, 0.42, 0.69), vec3(0.79, 0.82, 1.00), vec3(1.00, 0.82, 0.40), // geode cells
        vec3(0.08, 0.13, 0.24), vec3(0.23, 0.43, 0.65), vec3(0.88, 0.98, 0.99), vec3(0.61, 0.36, 0.90)  // storm world
    );
    return p[clamp(kind, 0, 8) * 4 + stop];
}

// Re-tone a palette colour onto the accent ramp (black -> accent -> white),
// keeping its luminance so each family's terrain still reads.
vec3 toAccent(vec3 c) {
    const vec3 luma = vec3(0.2126, 0.7152, 0.0722);
    float lum = dot(c, luma);
    vec3 a = accent.rgb;
    float al = clamp(dot(a, luma), 0.05, 0.95);
    return lum < al ? a * (lum / al) : mix(a, vec3(1.0), (lum - al) / (1.0 - al));
}

vec3 cellHash(vec3 c) {
    return fract(sin(vec3(dot(c, vec3(127.1, 311.7, 74.7)),
                          dot(c, vec3(269.5, 183.3, 246.1)),
                          dot(c, vec3(113.5, 271.9, 124.6)))) * 43758.5453);
}

float crater(vec3 p, vec3 center, float radius, vec3 light) {
    center = normalize(center);
    float d = distance(p, center) / radius;
    float floorMask = 1.0 - smoothstep(0.56, 0.92, d);
    float wall = smoothstep(0.38, 0.84, d) * (1.0 - smoothstep(0.89, 1.22, d));
    vec3 inward = center - dot(center, p) * p;
    float wallLight = dot(inward, light) / max(length(inward), 0.001);
    return -46.0 * floorMask + wall * (25.0 + 83.0 * wallLight);
}

float lunarTerrain(vec3 p, vec3 light) {
    // Broad, irregular maria remain visible when the moon is only 22 pixels wide.
    float terrain = sin(dot(p, vec3(4.0, -3.0, 5.0)))
                  + 0.48 * sin(dot(p, vec3(-9.0, 8.0, 2.0)))
                  + 0.25 * sin(dot(p, vec3(15.0, 12.0, -7.0)));
    float tone = mix(100.0, 208.0, smoothstep(-0.62, 0.48, terrain));
    tone += 9.0 * sin(23.0 * p.x + 4.0 * cos(19.0 * p.y)) * sin(17.0 * p.z);
    tone += crater(p, vec3(-0.55, -0.28, 0.79), 0.29, light);
    tone += crater(p, vec3( 0.37,  0.34, 0.86), 0.23, light);
    tone += crater(p, vec3( 0.72, -0.38, 0.58), 0.18, light);
    tone += crater(p, vec3(-0.68,  0.54, 0.48), 0.16, light);
    tone += crater(p, vec3( 0.55, -0.16,-0.82), 0.31, light);
    tone += crater(p, vec3(-0.60,  0.34,-0.72), 0.24, light);
    tone += crater(p, vec3(-0.21, -0.63,-0.75), 0.15, light);
    return clamp(tone / 255.0, 0.0, 1.0);
}

vec2 terrain(vec3 p, int kind, vec3 terrainLight) {
    float x = p.x, y = p.y, z = p.z;
    float phase = float(kind) * 1.83;
    float lon = atan(x, z) + phase;
    float tone;
    bool accent = false;

    if (kind == 0) {
        float fault = abs(sin(2.0 * lon + 2.8 * y + 0.65 * sin(5.0 * y)) * cos(3.0 * y - x));
        accent = fault < 0.12;
        tone = accent ? 210.0 : fault < 0.34 ? 24.0 : 220.0 + 32.0 * sin(4.0 * x + 3.0 * z + phase);
    } else if (kind == 1) {
        float storm = length(vec2(1.9 * sin(lon / 2.0), 2.6 * (y - 0.22)));
        float band = sin(10.0 * y + 0.85 * sin(2.0 * lon + 4.0 * y));
        accent = storm < 0.34 || (storm > 0.62 && band < -0.90);
        tone = storm < 0.62 ? (storm < 0.34 ? 230.0 : storm < 0.46 ? 30.0 : 250.0)
             : accent ? 198.0 : band < -0.32 ? 35.0 : band > 0.2 ? 242.0 : 145.0;
    } else if (kind == 2) {
        float vein = abs(sin(4.0 * lon + 5.0 * y + sin(7.0 * y)));
        accent = vein < 0.27;
        tone = accent ? 255.0 : vein < 0.48 ? 138.0 : 40.0 + 26.0 * cos(7.0 * y - 3.0 * lon);
    } else if (kind == 3) {
        float land = cos(2.0 * lon - 2.0 * y) + 0.6 * sin(5.0 * lon + 8.0 * y);
        accent = land < 0.36 && abs(y) < 0.77;
        tone = abs(y) > 0.77 ? 248.0 : accent ? 102.0 : 186.0 + 49.0 * sin(8.0 * y - lon);
    } else if (kind == 4) {
        return vec2(lunarTerrain(p, terrainLight), 1.0);
    } else if (kind == 5) {
        float belt = sin(21.0 * y + 0.21 * sin(3.0 * lon));
        accent = belt < -0.75;
        tone = accent ? 218.0 : 170.0 + 76.0 * belt;
    } else if (kind == 6) {
        float dune = sin(15.0 * lon + 8.0 * y + 4.0 * sin(5.0 * y));
        tone = dune > 0.45 ? 252.0 : dune < -0.32 ? 80.0 : 175.0;
    } else if (kind == 7) {
        // Geode world: irregular crystal cells split by glowing seams.
        vec3 q = 2.4 * p + phase;
        vec3 cell = floor(q);
        float d1 = 8.0, d2 = 8.0, id = 0.0;
        for (int i = -1; i <= 1; i++)
        for (int j = -1; j <= 1; j++)
        for (int k = -1; k <= 1; k++) {
            vec3 o = vec3(float(i), float(j), float(k));
            vec3 h = cellHash(cell + o);
            float d = length(q - cell - o - 0.1 - 0.8 * h);
            if (d < d1) { d2 = d1; d1 = d; id = h.x; }
            else if (d < d2) d2 = d;
        }
        accent = d2 - d1 < 0.09;
        tone = accent ? 235.0 : clamp(80.0 + 150.0 * id - 70.0 * d1, 30.0, 230.0);
    } else {
        vec2 storm = vec2(sin(lon), y - 0.23 * cos(lon));
        float spiral = cos(2.0 * atan(storm.y, storm.x) + 14.0 * length(storm));
        tone = spiral > 0.15 ? 255.0 : spiral < -0.55 ? 63.0 : 158.0;
    }
    return vec2(tone / 255.0, accent ? 0.5 : 1.0);
}

void main() {
    vec2 point = 2.0 * qt_TexCoord0 - 1.0;
    float r = length(point);
    if (r >= 1.0) {
        if (printMode > 0.5)
            discard;  // blending is off in print mode; keep what lies behind
        fragColor = vec4(0.0);
        return;
    }
    vec3 normal = vec3(point, sqrt(max(0.0, 1.0 - dot(point, point))));
    // Reverse the view tilt and globe rotation to locate the visible terrain.
    float y = 0.96 * normal.y + 0.28 * normal.z;
    float z = -0.28 * normal.y + 0.96 * normal.z;
    float s = sin(spin), c = cos(spin);
    float lon = atan(c * normal.x - s * z, s * normal.x + c * z);
    float lat = asin(clamp(y, -1.0, 1.0));
    vec3 light = vec3(0.8 * cos(bearing), 0.8 * sin(bearing), 0.6);
    float illumination = max(0.0, dot(normal, light));
    int kind = int(family);
    vec3 terrainLight = light;
    if (kind == 4) {
        // Apply the same inverse tilt and spin to the light as to the terrain.
        float lightZ = -0.28 * light.y + 0.96 * light.z;
        terrainLight = vec3(c * light.x - s * lightZ, 0.96 * light.y + 0.28 * light.z,
                            s * light.x + c * lightZ);
    }
    if (printMode > 0.5) {
        // Continuous terrain (no facets): halftone dots carry the gradients.
        vec2 surface = terrain(vec3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon)), kind, terrainLight);
        // Most terrain sits between shadow and mid so the globe prints with
        // solid ink coverage; only the brightest features reach the light stop.
        float t = smoothstep(0.0, 1.0, surface.x);
        vec3 base = t < 0.75 ? mix(paletteColor(kind, 0), paletteColor(kind, 1), t / 0.75)
                             : mix(paletteColor(kind, 1), paletteColor(kind, 2), (t - 0.75) / 0.25 * 0.6);
        // Push saturation so each family reads as a distinct ink mix.
        float grey = dot(base, vec3(0.299, 0.587, 0.114));
        base = clamp(mix(vec3(grey), base, 1.35), 0.0, 1.0);
        if (surface.y < 1.0)
            base = mix(paletteColor(kind, 3), paletteColor(kind, 2), 0.25 * t);
        base = toAccent(base);
        // Soft terminator, limb darkening and a lit rim for strong tone ramps.
        float day = smoothstep(-0.15, 0.55, dot(normal, normalize(light)));
        float limb = mix(0.72, 1.0, normal.z);
        float rimLight = smoothstep(0.80, 0.98, r) * max(0.0, dot(point, light.xy)) * 0.35;
        vec3 col = base * (0.12 + 0.88 * day) * limb + 0.6 * rimLight + 0.18 * highlight * day;
        float cover = (1.0 - smoothstep(1.0 - fwidth(r), 1.0, r)) * qt_Opacity;
        fragColor = vec4(clamp(col, 0.0, 1.0), 1.0) * printMarker * cover;
        return;
    }
    // Keep the moon's crater rims round while the other families retain their facets.
    if (kind != 4) {
        float row = floor((lat + pi / 2.0) * 16.0 / pi);
        float offset = 0.5 * mod(row, 2.0);
        lon = (floor(lon * 18.0 / pi - offset) + offset + 0.5) * pi / 18.0;
        lat = (row + 0.5) * pi / 16.0 - pi / 2.0;
    }
    vec2 material = terrain(vec3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon)), kind, terrainLight);
    // Lift the sunward terrain and catch the light along the edge of the globe.
    float rim = smoothstep(0.75, 0.96, r) * max(0.0, dot(point, light.xy));
    float value = min(1.0, material.x * (0.48 + 0.18 * highlight + (0.64 + 0.42 * highlight) * illumination)
        + 0.52 * highlight * rim);
    float edge = 1.0 - smoothstep(1.0 - fwidth(r), 1.0, r);
    fragColor = vec4(value * material.y, value, value * material.y, 1.0) * edge * qt_Opacity;
}
