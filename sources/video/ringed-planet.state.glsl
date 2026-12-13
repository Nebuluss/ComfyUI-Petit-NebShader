// ringed-planet.state.glsl — Mean-shift tracker for the moon, driven by brightness. @state 4x1
// texel 0 = (centre.x, centre.y, radius, 1) in p-space, p = (2*frag - res) / res.y.
// texels 1 to 3 measure the plate for the operator: airlight and grain, limb width and peak, colour of the light.
// Sources for the retained library routines (Shader Skills, MIT):
// - shader-skills/skills/shader-art-coding/glsl/common.glsl:
//     PI
// - shader-skills/skills/shader-art-coding/glsl/color.glsl:
//     srgbToLinear, luminance

// --- common.glsl: PI ---
const float RP_PI  = 3.14159265358979;
const float RP_TAU = 6.28318530717959;

// --- color.glsl: srgbToLinear, luminance ---
// Exact sRGB decode (EOTF): encoded [0,1] -> linear.
vec3 rp_srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
// Relative luminance of linear Rec.709 / sRGB color.
float rp_luminance(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

// --- Ringed planet ---
const int RP_GRID_X = 192;
const int RP_GRID_Y = 108;
const float RP_LEVEL_LO = 0.45;       // linear luminance fully outside the disc (its halo is dimmer than this)
const float RP_LEVEL_HI = 0.80;       // ... and fully inside
const float RP_FOLLOW = 0.35;         // temporal blend toward the new measurement
const vec2 RP_FIRST_GUESS = vec2(-0.07, 0.26);
const float RP_AIR_INNER = 6.6;       // sky ring for the airlight, in moon radii: just outside the planet's disc
const float RP_SETTLE = 0.12;         // temporal blend of the measurements
const float RP_FIRST_WINDOW = 0.6;    // search radius on the first frame: keeps the glitter on the water out

float rp_targetMask(vec2 uv) {
    return smoothstep(RP_LEVEL_LO, RP_LEVEL_HI, rp_luminance(rp_srgbToLinear(textureLod(uPlate, uv, 1.0).rgb)));
}

vec2 rp_toUV(vec2 p) { return (p * uSize.y + uSize) / (2.0 * uSize); }
float rp_displayLuma(vec2 p, float lod) { return dot(textureLod(uPlate, rp_toUV(p), lod).rgb, vec3(0.2126, 0.7152, 0.0722)); }

// Texel 1: the air the planet will be seen through. rgb = mean linear colour of the sky in a ring just outside
// the planet's disc, a = grain there (standard deviation of display luma, from the plate minus its own blur).
vec4 rp_airlight(vec3 moon) {
    vec3 sum = vec3(0.0); float grain = 0.0;
    for (int k = 0; k < 3; k++) for (int i = 0; i < 48; i++) {
        float a = RP_TAU * (float(i) + 0.5) / 48.0;
        vec2 p = moon.xy + moon.z * (RP_AIR_INNER + 0.6 * float(k)) * vec2(cos(a), sin(a));
        sum += rp_srgbToLinear(textureLod(uPlate, rp_toUV(p), 3.0).rgb);
        grain += abs(rp_displayLuma(p, 0.0) - rp_displayLuma(p, 2.0));
    }
    return vec4(sum / 144.0, 1.2533 * grain / 144.0);   // mean |x| of a Gaussian is sigma * sqrt(2 / pi)
}

// Texel 2: how the camera drew the moon. x = width of its limb in pixels (contrast over steepest slope),
// y = its peak linear luminance, zw = unused.
vec4 rp_optics(vec3 moon) {
    float stepP = 1.3 * moon.z / 24.0, stepPx = stepP * 0.5 * uSize.y;
    float width = 0.0, peak = 0.0;
    for (int i = 0; i < 24; i++) {
        float a = RP_TAU * (float(i) + 0.5) / 24.0;
        vec2 dir = vec2(cos(a), sin(a));
        float prev = rp_displayLuma(moon.xy + dir * 0.5 * moon.z, 0.0), first = prev, slope = 1e-4;
        for (int j = 1; j <= 24; j++) {
            float cur = rp_displayLuma(moon.xy + dir * (0.5 * moon.z + stepP * float(j)), 0.0);
            slope = max(slope, (prev - cur) / stepPx);
            prev = cur;
        }
        width += (first - prev) / slope;
    }
    for (int j = -2; j <= 2; j++) for (int i = -2; i <= 2; i++)
        peak = max(peak, rp_luminance(rp_srgbToLinear(textureLod(uPlate, rp_toUV(moon.xy + 0.3 * moon.z * vec2(i, j)), 0.0).rgb)));
    return vec4(width / 24.0, peak, 0.0, 1.0);
}

// Texel 3: the colour of the moon's light, normalised to luminance 1.
vec4 rp_lightColour(vec3 moon) {
    vec3 c = rp_srgbToLinear(textureLod(uPlate, rp_toUV(moon.xy), 3.0).rgb);
    return vec4(c / max(rp_luminance(c), 1e-3), 1.0);
}

vec4 rp_track() {

    float aspect = uSize.x / uSize.y;
    vec4 prev = stateAt(0);
    bool fresh = uFrame == 0 || prev.w < 0.5;
    vec2 centre = fresh ? RP_FIRST_GUESS : prev.xy;
    float radius = fresh ? RP_FIRST_WINDOW / 2.2 : prev.z;
    float cell = (2.0 * aspect / float(RP_GRID_X)) * (2.0 / float(RP_GRID_Y));
    for (int it = 0; it < 4; it++) {
        float window = max(2.2 * radius, 0.06);
        vec3 acc = vec3(0.0);
        for (int j = 0; j < RP_GRID_Y; j++) {
            for (int i = 0; i < RP_GRID_X; i++) {
                vec2 uv = (vec2(float(i), float(j)) + 0.5) / vec2(float(RP_GRID_X), float(RP_GRID_Y));
                vec2 p = (uv * 2.0 - 1.0) * vec2(aspect, 1.0);
                float w = rp_targetMask(uv) * (1.0 - smoothstep(0.9 * window, window, length(p - centre)));
                acc += vec3(p * w, w);
            }
        }
        if (acc.z < 1e-4) break;
        centre = acc.xy / acc.z;
        radius = sqrt(acc.z * cell / RP_PI);
    }
    vec3 now = vec3(centre, radius);
    return vec4(fresh ? now : mix(prev.xyz, now, RP_FOLLOW), 1.0);
}

vec4 update(ivec2 texel) {
    if (texel.y != 0 || texel.x > 3) return vec4(0.0);
    if (texel.x == 0) return rp_track();
    // the measurements follow last frame's track and settle slowly, so grain in one frame cannot make them flicker
    vec4 moonState = stateAt(0), prev = stateAt(texel.x);
    if (moonState.w < 0.5) return vec4(0.0);
    vec4 now = texel.x == 1 ? rp_airlight(moonState.xyz) : (texel.x == 2 ? rp_optics(moonState.xyz) : rp_lightColour(moonState.xyz));
    return prev.w < 0.5 && texel.x != 1 ? now : (uFrame < 2 ? now : mix(prev, now, RP_SETTLE));
}
