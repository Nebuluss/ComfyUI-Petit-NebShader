// flooded-square.state.glsl — Measures the plate for the water: sky colour, grain and black level. @state 4x1
// texel 0 = rgb mean linear colour of the sky along the top of the frame, a = grain there (std of display luma).
// texel 1 = rgb the darkest blurred colour in the frame (linear): the plate's black, a = 1.
// Sources for the retained library routines (Shader Skills, MIT):
// - shader-skills/skills/shader-art-coding/glsl/color.glsl:
//     srgbToLinear, luminance

// --- color.glsl: srgbToLinear, luminance ---
vec3 fs_srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
float fs_luminance(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

// --- Flooded square ---
const float FS_SKY_TOP = 0.93;        // the sky band, in uv from the bottom of the frame
const float FS_SETTLE = 0.12;         // temporal blend of the measurements

vec4 fs_sky() {
    vec3 sum = vec3(0.0); float grain = 0.0;
    for (int j = 0; j < 3; j++) for (int i = 0; i < 48; i++) {
        vec2 uv = vec2((float(i) + 0.5) / 48.0, FS_SKY_TOP + 0.02 * float(j));
        sum += fs_srgbToLinear(textureLod(uPlate, uv, 3.0).rgb);
        grain += abs(fs_luminance(textureLod(uPlate, uv, 0.0).rgb) - fs_luminance(textureLod(uPlate, uv, 2.0).rgb));
    }
    return vec4(sum / 144.0, 1.2533 * grain / 144.0);   // mean |x| of a Gaussian is sigma * sqrt(2 / pi)
}

vec4 fs_black() {
    vec3 dark = vec3(1.0);
    for (int j = 0; j < 18; j++) for (int i = 0; i < 32; i++) {
        vec3 c = fs_srgbToLinear(textureLod(uPlate, (vec2(i, j) + 0.5) / vec2(32.0, 18.0), 3.0).rgb);
        if (fs_luminance(c) < fs_luminance(dark)) dark = c;
    }
    return vec4(dark, 1.0);
}

vec4 update(ivec2 texel) {
    if (texel.y != 0 || texel.x > 1) return vec4(0.0);
    vec4 now = texel.x == 0 ? fs_sky() : fs_black();
    return uFrame == 0 ? now : mix(stateAt(texel.x), now, FS_SETTLE);
}
