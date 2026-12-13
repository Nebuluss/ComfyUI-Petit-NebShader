// coast-styles.glsl — Eleven whole-frame styles in one operator.
// Prompt: "restyle the drive". Phase parameter: position in the clip (0..1), unused here.
// Pick one with --define STYLE=n (0 anime cel, 1 neon, 2 ballpoint, 3 thermal, 4 woodblock, 5 pixel art, 6 art nouveau,
// 7 risograph, 8 chalkboard, 9 pop art, 10 watercolor).
// @whole-frame: selection() is the whole frame, so nothing is protected: a style is a function of the frame alone.
// Self-contained: the hash and value noise below are written for this operator.

// --- Coast styles ---
#ifndef STYLE
#define STYLE 0
#endif

vec3 cs_plate(vec2 px) { return texture(uPlate, px / uSize).rgb; }
vec3 cs_plateLod(vec2 px, float lod) { return textureLod(uPlate, px / uSize, lod).rgb; }
float cs_luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }
vec3 cs_saturate3(vec3 c, float s) { return clamp(mix(vec3(cs_luma(c)), c, s), 0.0, 1.0); }

uint cs_pcg(uint v) { uint s = v * 747796405u + 2891336453u; uint w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u; return (w >> 22u) ^ w; }
float cs_hash1(vec2 p) { ivec2 i = ivec2(floor(p)); return float(cs_pcg(uint(i.x) + cs_pcg(uint(i.y))) >> 8u) / 16777216.0; }
vec2 cs_hash2(vec2 p) { return vec2(cs_hash1(p), cs_hash1(p + 91.7)); }
float cs_vnoise(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
    return mix(mix(cs_hash1(i), cs_hash1(i + vec2(1, 0)), f.x), mix(cs_hash1(i + vec2(0, 1)), cs_hash1(i + vec2(1, 1)), f.x), f.y); }
mat2 cs_rot(float a) { float c = cos(a), s = sin(a); return mat2(c, -s, s, c); }

// Luminance gradient over a footprint of w pixels.
vec2 cs_gradient(vec2 px, float w, float lod) {
    return vec2(cs_luma(cs_plateLod(px + vec2(w, 0), lod)) - cs_luma(cs_plateLod(px - vec2(w, 0), lod)),
                cs_luma(cs_plateLod(px + vec2(0, w), lod)) - cs_luma(cs_plateLod(px - vec2(0, w), lod)));
}
float cs_edge(vec2 px, float w, float lod) {
    vec2 g = cs_gradient(px, w, lod);
    vec3 a = cs_plateLod(px + vec2(w, 0), lod) - cs_plateLod(px - vec2(w, 0), lod), b = cs_plateLod(px + vec2(0, w), lod) - cs_plateLod(px - vec2(0, w), lod);
    return max(length(g), 0.6 * sqrt(dot(a, a) + dot(b, b)));
}


// Kuwahara: mean of the calmest of four neighbourhoods. Flattens texture, keeps edges.
vec3 cs_kuwahara(vec2 px, float stepPx, float lod) {
    vec3 best = vec3(0.0); float bestVar = 1e9;
    for (int k = 0; k < 4; k++) {
        vec2 dir = vec2(k % 2 == 0 ? 1.0 : -1.0, k < 2 ? 1.0 : -1.0);
        vec3 m = vec3(0.0), s = vec3(0.0);
        for (int j = 0; j < 4; j++) for (int i = 0; i < 4; i++) { vec3 c = cs_plateLod(px + dir * vec2(i, j) * stepPx, lod); m += c; s += c * c; }
        m /= 16.0; s = s / 16.0 - m * m;
        float v = s.r + s.g + s.b;
        if (v < bestVar) { bestVar = v; best = m; }
    }
    return best;
}
float cs_outline(vec2 px, float w) { return smoothstep(0.06, 0.17, cs_edge(px, w, 0.5 * w)); }
float cs_fbm2(vec2 p) { return 0.5 * cs_vnoise(p) + 0.25 * cs_vnoise(p * 2.03 + 7.0) + 0.125 * cs_vnoise(p * 4.1 + 3.0) + 0.125 * cs_vnoise(p * 8.2); }

#if STYLE == 0  // ANIME CEL: flat colour, two hard shade steps, ink outlines
vec3 cs_style(vec2 px) {
    vec3 c = cs_kuwahara(px, 2.4, 1.2);
    float g = cs_luma(c);
    vec3 hue = c / max(g, 0.04);
    float tone = g < 0.20 ? 0.16 : (g < 0.46 ? 0.42 : (g < 0.80 ? 0.72 : 0.96));     // shadow, mid, light, highlight
    tone = mix(tone, g, 0.30);
    vec3 o = cs_saturate3(clamp(hue * tone, 0.0, 1.0), 1.45);
    o = mix(o, o * vec3(0.72, 0.74, 0.95), step(g, 0.20));                           // shadows lean blue
    return mix(o, vec3(0.10, 0.08, 0.14), cs_outline(px, 1.5));
}
#elif STYLE == 1  // NEON: edges become glass tubes on black, each in the nearest sign colour
vec3 cs_tube(vec3 c) {
    float m = max(c.r, max(c.g, c.b)), n = min(c.r, min(c.g, c.b));
    if (m - n < 0.10) return vec3(0.25, 0.85, 1.0);
    vec3 h = (c - n) / (m - n);
    if (h.r > 0.99) return h.g > 0.55 ? vec3(1.0, 0.85, 0.10) : (h.b > 0.35 ? vec3(1.0, 0.15, 0.75) : vec3(1.0, 0.25, 0.20));
    if (h.g > 0.99) return h.r > 0.6 ? vec3(1.0, 0.85, 0.10) : vec3(0.20, 1.0, 0.45);
    return h.r > 0.5 ? vec3(0.75, 0.25, 1.0) : vec3(0.15, 0.75, 1.0);
}
vec3 cs_style(vec2 px) {
    float core = smoothstep(0.10, 0.22, cs_edge(px, 1.6, 1.0));
    float glow = smoothstep(0.03, 0.22, cs_edge(px, 5.0, 2.8)) + 0.6 * smoothstep(0.02, 0.16, cs_edge(px, 12.0, 4.2));
    vec3 col = cs_tube(cs_saturate3(cs_plateLod(px, 4.0), 2.0));
    vec3 o = col * (0.30 * glow) + mix(col, vec3(1.0), 0.55) * core;
    return o + vec3(0.012, 0.0, 0.03);
}
#elif STYLE == 2  // BALLPOINT: blue pen on white paper, scribbled denser in the shadows, colour only where it is strong
float cs_scribble(vec2 px, float angle, float spacing) {
    vec2 q = cs_rot(angle) * px;
    q.y += 2.4 * sin(q.x * 0.06 + angle * 5.0) + 2.0 * cs_vnoise(q * vec2(0.03, 0.25));
    float pressure = 0.55 + 0.45 * cs_vnoise(vec2(q.x * 0.02, floor(q.y / spacing) * 3.1));
    return smoothstep(1.3, 0.35, abs(fract(q.y / spacing) - 0.5) * spacing) * pressure;
}
vec3 cs_style(vec2 px) {
    vec3 c = cs_plateLod(px, 1.5);
    float g = smoothstep(0.03, 0.95, cs_luma(c));
    float ink = 0.0;
    ink = max(ink, cs_scribble(px, 0.55, 6.0) * smoothstep(0.78, 0.55, g));
    ink = max(ink, cs_scribble(px, -0.80, 6.0) * smoothstep(0.52, 0.34, g));
    ink = max(ink, cs_scribble(px, 1.35, 5.0) * smoothstep(0.32, 0.14, g));
    ink = max(ink, cs_outline(px + 1.2 * vec2(cs_vnoise(px * 0.08), cs_vnoise(px * 0.08 + 9.0)), 1.3));
    vec3 paper = vec3(0.97, 0.96, 0.93) * (0.98 + 0.02 * cs_vnoise(px * 0.7));
    vec3 wash = cs_saturate3(cs_plateLod(px, 3.0), 1.5);
    float strong = smoothstep(0.22, 0.42, max(wash.r, max(wash.g, wash.b)) - min(wash.r, min(wash.g, wash.b)));
    paper = mix(paper, mix(paper, wash, 0.75), strong * (0.75 + 0.25 * cs_scribble(px, 0.2, 4.0)));
    return mix(paper, vec3(0.10, 0.16, 0.62), 0.9 * ink);
}
#elif STYLE == 3  // THERMAL: brightness read as heat
vec3 cs_style(vec2 px) {
    vec3 c = cs_plateLod(px, 1.6);
    float t = smoothstep(0.04, 0.96, 0.75 * cs_luma(c) + 0.35 * c.r - 0.10 * c.b);
    vec3 o = mix(vec3(0.05, 0.00, 0.30), vec3(0.45, 0.00, 0.75), smoothstep(0.0, 0.25, t));
    o = mix(o, vec3(0.95, 0.10, 0.45), smoothstep(0.22, 0.48, t));
    o = mix(o, vec3(1.00, 0.55, 0.05), smoothstep(0.45, 0.70, t));
    o = mix(o, vec3(1.00, 0.95, 0.25), smoothstep(0.68, 0.88, t));
    return mix(o, vec3(1.0), smoothstep(0.90, 1.0, t));
}
#elif STYLE == 4  // WOODBLOCK: a few flat muted colours, carved key lines, grain of the block in the flats
vec3 cs_style(vec2 px) {
    vec3 c = cs_kuwahara(px, 2.8, 1.6);
    float g = cs_luma(c);
    c = cs_saturate3(c, 0.85);
    c = floor(c * 4.0 + 0.5) / 4.0;
    c = mix(c, vec3(0.90, 0.84, 0.70), 0.22) * vec3(1.0, 0.97, 0.90);                 // printed on warm paper
    float sky = smoothstep(0.08, 0.30, c.b - c.r) * smoothstep(0.35, 0.65, g);
    c = mix(c, c * mix(1.12, 0.78, px.y / uSize.y), sky);                       // bokashi: graded wipe in the sky
    float grain = cs_vnoise(vec2(px.x * 0.012 + 3.0 * cs_vnoise(px * 0.004), px.y * 0.6));
    c *= 0.93 + 0.09 * grain;
    float w = 1.4 + 1.4 * cs_vnoise(px * 0.02);
    float key = smoothstep(0.07, 0.15, cs_edge(px, w, 0.8));
    return mix(c, vec3(0.13, 0.12, 0.16), key * (0.85 + 0.15 * grain));
}
#elif STYLE == 5  // PIXEL ART: big pixels, a small palette with ordered dither, dark outlines
vec3 cs_style(vec2 px) {
    const float B = 6.0;
    vec2 b = floor(px / B), centre = (b + 0.5) * B;
    vec3 c = cs_saturate3(cs_plateLod(centre, 2.6), 1.5);
    int m[16] = int[16](0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);
    float t = (float(m[(int(b.y) & 3) * 4 + (int(b.x) & 3)]) + 0.5) / 16.0 - 0.5;
    c = floor(c * 4.0 + 0.5 + 0.55 * t) / 4.0;
    float e = smoothstep(0.10, 0.16, cs_edge(centre, B, 2.4));
    return mix(c, c * 0.22, e);
}
#elif STYLE == 6  // ART NOUVEAU: poster flats in ochre and sage, brown contour lines, an ornamental border
vec3 cs_style(vec2 px) {
    vec3 c = cs_kuwahara(px, 2.6, 1.5);
    c = floor(cs_saturate3(c, 0.80) * 5.0 + 0.5) / 5.0;
    c = mix(c, vec3(0.86, 0.76, 0.56), 0.30) * vec3(1.02, 0.97, 0.86);
    float w = 1.6 + 1.2 * cs_vnoise(px * 0.015);
    c = mix(c, vec3(0.28, 0.16, 0.08), smoothstep(0.07, 0.15, cs_edge(px, w, 0.9)));
    // border: a band with a whiplash vine and roundels at the corners
    vec2 r = uSize, d2 = min(px, r - px);
    float d = min(d2.x, d2.y), band = 46.0;
    if (d < band) {
        float s = d2.x < d2.y ? px.y : px.x;                                         // distance along the side
        float u = d / band;
        vec3 o = vec3(0.86, 0.72, 0.50);
        float vine = abs(u - 0.5 - 0.26 * sin(s * 0.045)) * band;
        float vine2 = abs(u - 0.5 + 0.26 * sin(s * 0.045 + 1.2)) * band;
        o = mix(o, vec3(0.42, 0.50, 0.30), smoothstep(3.6, 2.4, vine));
        o = mix(o, vec3(0.72, 0.36, 0.22), smoothstep(2.6, 1.6, vine2));
        vec2 leafCell = vec2(fract(s * 0.045 / 6.2832 + 0.25) - 0.5, u - 0.5);
        o = mix(o, vec3(0.80, 0.42, 0.30), smoothstep(0.11, 0.08, length(leafCell * vec2(3.0, 1.0)) ) );
        vec2 corner = min(px, r - px);
        o = mix(o, vec3(0.90, 0.80, 0.55), smoothstep(30.0, 28.0, length(corner - band * 0.5) + 6.0));
        o = mix(o, vec3(0.28, 0.16, 0.08), smoothstep(2.0, 0.8, abs(length(corner - band * 0.5) - 23.0)));
        o = mix(o, vec3(0.28, 0.16, 0.08), max(smoothstep(2.4, 1.2, abs(d - band + 1.5)), smoothstep(2.4, 1.2, abs(d - 3.0))));
        c = o;
    }
    return c * (0.95 + 0.05 * cs_vnoise(px * 0.5));
}
#elif STYLE == 7  // RISOGRAPH: three spot inks with grain, printed slightly out of register
float cs_inkLayer(vec2 px, int ch, float seed) {
    vec3 c = cs_plateLod(px, 1.6);
    float v = ch == 0 ? 1.0 - c.g : (ch == 1 ? 1.0 - c.r : 1.0 - c.b);
    v = 0.78 * smoothstep(0.10, 1.0, v);
    float grain = 0.6 * cs_hash1(px * 0.5 + seed) + 0.4 * cs_vnoise(px * 0.9 + seed);
    return smoothstep(grain - 0.22, grain + 0.22, v * 1.05);
}
vec3 cs_style(vec2 px) {
    vec3 paper = vec3(0.96, 0.94, 0.88) * (0.97 + 0.03 * cs_vnoise(px * 0.4));
    paper *= mix(vec3(1.0), vec3(1.00, 0.86, 0.12), 0.85 * cs_inkLayer(px + vec2(-2.0, 1.0), 2, 5.0));    // yellow
    paper *= mix(vec3(1.0), vec3(1.00, 0.28, 0.55), 0.90 * cs_inkLayer(px, 0, 17.0));                      // fluorescent pink
    paper *= mix(vec3(1.0), vec3(0.00, 0.62, 0.66), 0.90 * cs_inkLayer(px + vec2(3.0, -2.0), 1, 41.0));    // teal
    return paper;
}
#elif STYLE == 8  // CHALKBOARD: dusty chalk on dark green slate; lines for edges, rubbed colour for the light areas
vec3 cs_style(vec2 px) {
    vec3 board = vec3(0.10, 0.20, 0.16) * (0.85 + 0.30 * cs_fbm2(px * 0.006)) + 0.03 * cs_vnoise(px * vec2(0.01, 0.3));
    float tooth = cs_hash1(px * 0.5) * 0.55 + cs_vnoise(px * 0.9) * 0.45;                    // the board's roughness breaks the chalk up
    vec3 c = cs_plateLod(px, 2.0);
    float g = smoothstep(0.12, 0.90, cs_luma(c));
    vec2 q = cs_rot(0.6) * px;
    float rub = (0.55 + 0.45 * sin(q.y * 0.9 + 2.0 * cs_vnoise(q * 0.05))) * smoothstep(0.30, 0.62, tooth + 0.45 * g);
    vec3 chalk = mix(vec3(0.93), cs_saturate3(c, 1.4) * 0.6 + 0.42, 0.75);
    vec3 o = mix(board, chalk, 0.85 * smoothstep(0.0, 0.7, g) * rub);
    float line = smoothstep(0.06, 0.16, cs_edge(px + 1.5 * vec2(cs_vnoise(px * 0.05), cs_vnoise(px * 0.05 + 4.0)), 1.6, 0.9));
    return mix(o, vec3(0.95, 0.95, 0.90), line * smoothstep(0.22, 0.5, tooth + 0.25));
}
#elif STYLE == 9  // POP ART: loud flat colour, heavy black line, dots in the mid tones
vec3 cs_style(vec2 px) {
    vec3 c = cs_kuwahara(px, 2.6, 1.4);
    float g = cs_luma(c);
    c = cs_saturate3(c, 2.1);
    c = floor(c * 3.0 + 0.5) / 3.0;
    vec2 q = cs_rot(0.785) * px / 7.0;
    float dots = smoothstep(0.05, -0.05, length(fract(q) - 0.5) - 0.34);
    c = mix(c, c * 0.62, dots * smoothstep(0.62, 0.40, g) * smoothstep(0.12, 0.25, g));
    c = mix(c, vec3(0.04), step(g, 0.10));
    return mix(c, vec3(0.03), smoothstep(0.06, 0.12, cs_edge(px, 2.4, 1.2)));
}
#else  // WATERCOLOR: thin washes that pool at their edges, pigment settling in the paper, white left for the lights
vec3 cs_style(vec2 px) {
    vec2 wob = 5.0 * vec2(cs_fbm2(px * 0.012) - 0.5, cs_fbm2(px * 0.012 + 20.0) - 0.5);
    vec3 c = cs_kuwahara(px + wob, 3.2, 2.0);
    c = cs_saturate3(c, 1.25);
    float paperTex = 0.6 * cs_vnoise(px * 0.55) + 0.4 * cs_vnoise(px * 1.3 + 8.0);
    float load = 0.55 + 0.45 * cs_fbm2(px * 0.008 + 3.0);                                 // how much pigment the brush carried here
    vec3 pigment = 1.0 - c;                                                            // what the wash takes out of white paper
    float pool = smoothstep(0.02, 0.10, cs_edge(px + wob, 4.0, 2.2));                     // darker rim where a wash stopped
    float dens = (0.60 + 0.22 * load + 0.13 * pool) * (0.90 + 0.22 * (paperTex - 0.5));
    dens *= 1.0 - 0.85 * smoothstep(0.80, 0.97, cs_luma(c));                              // lights are bare paper
    vec3 paper = vec3(0.98, 0.97, 0.94) * (0.96 + 0.05 * paperTex);
    vec3 o = paper * (1.0 - clamp(pigment * dens, 0.0, 1.0));
    return mix(o, o * 0.72, 0.25 * smoothstep(0.08, 0.2, cs_edge(px, 1.2, 0.7)) * step(0.4, cs_vnoise(px * 0.2)));   // a little pencil showing through
}
#endif

float selection(vec2 uv) { return 1.0; }
vec3 material(vec2 uv, vec3 src, float phase) { return cs_style(pixel(uv)); }
