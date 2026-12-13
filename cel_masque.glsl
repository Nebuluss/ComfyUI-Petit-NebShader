//!HOOK MAIN
//!BIND HOOKED
//!SAVE HALFRES
//!WIDTH HOOKED.w 2 /
//!HEIGHT HOOKED.h 2 /
//!DESC Mip 1
vec4 hook() { return HOOKED_tex(HOOKED_pos); }

//!HOOK MAIN
//!BIND HALFRES
//!SAVE QUARTERRES
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!DESC Mip 2
vec4 hook() { return HALFRES_tex(HALFRES_pos); }

//!HOOK MAIN
//!BIND HOOKED
//!BIND HALFRES
//!BIND QUARTERRES
//!DESC Cel shader adapted for libplacebo from coast-styles.glsl STYLE=0
vec2 mirroredUV(vec2 p) {return 1.0-abs(1.0-mod(p,2.0));}
vec3 cs_plateLod(vec2 px, float level) {
    vec2 p = mirroredUV(px / (HOOKED_size * vec2(0.5, 1.0))) * vec2(0.5, 1.0);
    p.x = min(p.x, 0.5 - 2.0 / HOOKED_size.x);
    vec3 halfSize = HALFRES_tex(p).rgb;
    if (level < 1.) return mix(HOOKED_tex(p).rgb, halfSize, level);
    return mix(halfSize, QUARTERRES_tex(p).rgb, level - 1.);
}
float cs_luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }
vec3 cs_saturate3(vec3 c, float s) { return clamp(mix(vec3(cs_luma(c)), c, s), 0.0, 1.0); }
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

vec4 hook() {
    if (HOOKED_pos.x >= 0.5) return vec4(0.,0.,0.,1.);
    vec3 inputRGB = HOOKED_tex(HOOKED_pos).rgb;
    float m = clamp(HOOKED_tex(HOOKED_pos + vec2(0.5,0.)).r, 0., 1.);
    if (m < 0.00001) return vec4(inputRGB, 1.);
    vec3 cel = clamp(cs_style(HOOKED_pos * HOOKED_size), 0., 1.);
    return vec4(mix(inputRGB,cel,m), 1.);
}


