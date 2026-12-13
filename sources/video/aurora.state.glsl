// aurora.state.glsl — Measures the plate for the aurora: how soft the tree line is and how bright the sky gets. @state 4x1
// texel 0 = x: width of the tree line in pixels (contrast over steepest slope), y: peak linear luminance of the sky,
//           z: grain of the sky (std of display luma), w = 1.
// Sources for the retained library routines (Shader Skills, MIT):
// - shader-skills/skills/shader-art-coding/glsl/color.glsl:
//     srgbToLinear, luminance

// --- color.glsl: srgbToLinear, luminance ---
vec3 au_srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
float au_luminance(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

// --- Aurora ---
const float AU_SCAN_FROM = 0.55;      // the tree line lies between these heights, in uv from the bottom of the frame
const float AU_SCAN_TO = 0.92;
const float AU_SETTLE = 0.12;         // temporal blend of the measurements

vec4 update(ivec2 texel) {
    if (texel != ivec2(0, 0)) return vec4(0.0);
    float width = 0.0, columns = 0.0, peak = 0.0, grain = 0.0;
    int rows = int((AU_SCAN_TO - AU_SCAN_FROM) * uSize.y);
    for (int i = 0; i < 32; i++) {
        float x = (float(i) + 0.5) / 32.0;
        float prev = au_luminance(textureLod(uPlate, vec2(x, AU_SCAN_FROM), 0.0).rgb), lo = prev, hi = prev, slope = 1e-4;
        for (int j = 1; j < 400; j++) {
            if (j >= rows) break;
            float cur = au_luminance(textureLod(uPlate, vec2(x, AU_SCAN_FROM + float(j) / uSize.y), 0.0).rgb);
            slope = max(slope, cur - prev); lo = min(lo, cur); hi = max(hi, cur);
            prev = cur;
        }
        if (hi - lo > 0.08) { width += (hi - lo) / slope; columns += 1.0; }   // only columns that cross a silhouette
        vec2 skyUV = vec2(x, 0.95);
        peak = max(peak, au_luminance(au_srgbToLinear(textureLod(uPlate, vec2(x, AU_SCAN_TO), 3.0).rgb)));
        peak = max(peak, au_luminance(au_srgbToLinear(textureLod(uPlate, vec2(x, 0.75), 3.0).rgb)));
        grain += abs(au_luminance(textureLod(uPlate, skyUV, 0.0).rgb) - au_luminance(textureLod(uPlate, skyUV, 2.0).rgb));
    }
    vec4 now = vec4(columns > 0.0 ? width / columns : 1.0, peak, 1.2533 * grain / 32.0, 1.0);
    return uFrame == 0 ? now : mix(stateAt(0), now, AU_SETTLE);
}
