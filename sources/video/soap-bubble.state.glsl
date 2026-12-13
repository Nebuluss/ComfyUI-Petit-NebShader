// soap-bubble.state.glsl — Mean-shift tracker for the balloon, driven by a colour key. @state 4x1
// texel 0 = (centre.x, centre.y, radius, 1) in p-space, p = (2*frag - res) / res.y.
// texels 1 and 2 measure the plate for the operator: grain of the sky, edge width of the balloon, peak luminance.
// Sources for the retained library routines (Shader Skills, MIT):
// - shader-skills/skills/shader-art-coding/glsl/common.glsl:
//     PI, TAU
// - shader-skills/skills/shader-art-coding/glsl/color.glsl:
//     srgbToLinear, linearSrgbToOklab

// --- common.glsl: PI, TAU ---
const float SB_PI  = 3.14159265358979;
const float SB_TAU = 6.28318530717959;

// --- color.glsl: srgbToLinear, linearSrgbToOklab ---
// Exact sRGB decode (EOTF): encoded [0,1] -> linear.
vec3 sb_srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
// Linear sRGB -> Oklab (L in [0,1], a/b around [-0.4, 0.4]). Matrices from Bjorn Ottosson (public domain / MIT).
vec3 sb_linearSrgbToOklab(vec3 c) {
    vec3 lms = c * mat3(0.4122214708, 0.5363325363, 0.0514459929,
                        0.2119034982, 0.6806995451, 0.1073969566,
                        0.0883024619, 0.2817188376, 0.6299787005);
    lms = sign(lms) * pow(abs(lms), vec3(1.0 / 3.0));
    return lms * mat3(0.2104542553, 0.7936177850, -0.0040720468,
                      1.9779984951, -2.4285922050, 0.4505937099,
                      0.0259040371, 0.7827717662, -0.8086757660);
}

// --- Soap bubble ---
const int SB_GRID_X = 128;
const int SB_GRID_Y = 72;
const float SB_KEY_HUE = 0.50;        // Oklab hue of the balloon, radians
const float SB_KEY_HUE_WIDTH = 0.40;
const float SB_KEY_CHROMA_LO = 0.10;  // the pink of the horizon stays below this
const float SB_KEY_CHROMA_HI = 0.16;
const float SB_FOLLOW = 0.4;          // temporal blend toward the new measurement
const vec2 SB_FIRST_GUESS = vec2(0.05, 0.30);
const float SB_FIRST_WINDOW = 0.75;   // search radius on the first frame

float sb_targetMask(vec2 uv) {
    vec3 lab = sb_linearSrgbToOklab(sb_srgbToLinear(textureLod(uPlate, uv, 2.0).rgb));
    float d = abs(atan(lab.z, lab.y) - SB_KEY_HUE);
    d = min(d, SB_TAU - d);
    return (1.0 - smoothstep(0.6 * SB_KEY_HUE_WIDTH, SB_KEY_HUE_WIDTH, d)) * smoothstep(SB_KEY_CHROMA_LO, SB_KEY_CHROMA_HI, length(lab.yz));
}

vec2 sb_toUV(vec2 p) { return (p * uSize.y + uSize) / (2.0 * uSize); }
vec3 sb_display(vec2 p, float lod) { return textureLod(uPlate, sb_toUV(p), lod).rgb; }
float sb_displayLuma(vec2 p, float lod) { return dot(sb_display(p, lod), vec3(0.2126, 0.7152, 0.0722)); }

// Texel 1: a = grain of the sky around the balloon (standard deviation of display luma, plate minus its own blur),
// r = the brightest linear luminance anywhere in the plate, so nothing drawn outshines it.
vec4 sb_skyGrain(vec3 b) {
    float grain = 0.0;
    for (int k = 0; k < 3; k++) for (int i = 0; i < 48; i++) {
        float a = SB_TAU * (float(i) + 0.5) / 48.0;
        vec2 p = b.xy + b.z * (2.4 + 0.3 * float(k)) * vec2(cos(a), sin(a));
        grain += abs(sb_displayLuma(p, 0.0) - sb_displayLuma(p, 2.0));
    }
    float peak = 0.0;
    for (int j = 0; j < 18; j++) for (int i = 0; i < 32; i++)
        peak = max(peak, dot(sb_srgbToLinear(textureLod(uPlate, (vec2(i, j) + 0.5) / vec2(32.0, 18.0), 3.0).rgb), vec3(0.2126, 0.7152, 0.0722)));
    return vec4(peak, 0.0, 0.0, 1.2533 * grain / 144.0);   // mean |x| of a Gaussian is sigma * sqrt(2 / pi)
}

// Texel 2: x = width of the balloon's upper edge in pixels (colour contrast over steepest slope).
vec4 sb_optics(vec3 b) {
    float stepP = 1.2 * b.z / 24.0, stepPx = stepP * 0.5 * uSize.y, width = 0.0;
    for (int i = 0; i < 16; i++) {
        float a = radians(25.0 + 130.0 * (float(i) + 0.5) / 16.0);          // the envelope's upper arc: no basket there
        vec2 dir = vec2(cos(a), sin(a));
        vec3 inside = sb_display(b.xy + dir * 0.4 * b.z, 0.0);
        float prev = 0.0, slope = 1e-4;
        for (int j = 1; j <= 24; j++) {
            float cur = length(sb_display(b.xy + dir * (0.4 * b.z + stepP * float(j)), 0.0) - inside);
            slope = max(slope, (cur - prev) / stepPx);
            prev = cur;
        }
        width += prev / slope;
    }
    return vec4(width / 16.0, 0.0, 0.0, 1.0);
}

vec4 sb_track() {

    float aspect = uSize.x / uSize.y;
    vec4 prev = stateAt(0);
    bool fresh = uFrame == 0 || prev.w < 0.5;
    vec2 centre = fresh ? SB_FIRST_GUESS : prev.xy;
    float radius = fresh ? SB_FIRST_WINDOW / 1.6 : prev.z;
    float cell = (2.0 * aspect / float(SB_GRID_X)) * (2.0 / float(SB_GRID_Y));
    for (int it = 0; it < 4; it++) {
        float window = 1.6 * radius;
        vec3 acc = vec3(0.0);
        for (int j = 0; j < SB_GRID_Y; j++) {
            for (int i = 0; i < SB_GRID_X; i++) {
                vec2 uv = (vec2(float(i), float(j)) + 0.5) / vec2(float(SB_GRID_X), float(SB_GRID_Y));
                vec2 p = (uv * 2.0 - 1.0) * vec2(aspect, 1.0);
                float w = sb_targetMask(uv) * (1.0 - smoothstep(0.9 * window, window, length(p - centre)));
                acc += vec3(p * w, w);
            }
        }
        if (acc.z < 1e-4) break;
        centre = acc.xy / acc.z;
        radius = sqrt(acc.z * cell / SB_PI);
    }
    vec3 now = vec3(centre, radius);
    return vec4(fresh ? now : mix(prev.xyz, now, SB_FOLLOW), 1.0);
}

vec4 update(ivec2 texel) {
    if (texel.y != 0 || texel.x > 2) return vec4(0.0);
    if (texel.x == 0) return sb_track();
    // the measurements follow last frame's track and settle slowly, so one frame's grain cannot make them flicker
    vec4 balloon = stateAt(0), prev = stateAt(texel.x);
    if (balloon.w < 0.5) return vec4(0.0);
    vec4 now = texel.x == 1 ? sb_skyGrain(balloon.xyz) : sb_optics(balloon.xyz);
    return uFrame < 2 ? now : mix(prev, now, 0.12);
}
