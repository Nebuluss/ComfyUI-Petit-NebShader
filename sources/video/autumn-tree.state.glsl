// autumn-tree.state.glsl — Measures the plate for the foliage: the light's colour and how saturated the leaves are. @state 4x1
// texel 0 = (a, b) of the overcast sky in Oklab: the colour cast of the light, z = mean chroma of the green leaves, w = 1.
// Sources for the retained library routines (Shader Skills, MIT):
// - shader-skills/skills/shader-art-coding/glsl/color.glsl:
//     srgbToLinear, linearSrgbToOklab

// --- color.glsl: srgbToLinear, linearSrgbToOklab ---
vec3 at_srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
vec3 at_linearSrgbToOklab(vec3 c) {
    vec3 lms = c * mat3(0.4122214708, 0.5363325363, 0.0514459929,
                        0.2119034982, 0.6806995451, 0.1073969566,
                        0.0883024619, 0.2817188376, 0.6299787005);
    lms = sign(lms) * pow(abs(lms), vec3(1.0 / 3.0));
    return lms * mat3(0.2104542553, 0.7936177850, -0.0040720468,
                      1.9779984951, -2.4285922050, 0.4505937099,
                      0.0259040371, 0.7827717662, -0.8086757660);
}

// --- Autumn tree ---
const float AT_HUE_CENTRE = 2.05;     // the same leaf key as the operator
const float AT_HUE_WIDTH = 0.55;
const float AT_CHROMA_LO = 0.034;
const float AT_CHROMA_HI = 0.050;
const float AT_SETTLE = 0.12;         // temporal blend of the measurements

vec4 update(ivec2 texel) {
    if (texel != ivec2(0, 0)) return vec4(0.0);
    vec3 sky = vec3(0.0), leaf = vec3(0.0);
    for (int j = 0; j < 54; j++) for (int i = 0; i < 96; i++) {
        vec3 lab = at_linearSrgbToOklab(at_srgbToLinear(textureLod(uPlate, (vec2(i, j) + 0.5) / vec2(96.0, 54.0), 2.0).rgb));
        float chroma = length(lab.yz), hue = atan(lab.z, lab.y);
        float isSky = smoothstep(0.86, 0.92, lab.x) * (1.0 - smoothstep(0.02, 0.04, chroma));          // bright and nearly neutral
        float isLeaf = (1.0 - smoothstep(AT_HUE_WIDTH * 0.7, AT_HUE_WIDTH, abs(hue - AT_HUE_CENTRE))) * smoothstep(AT_CHROMA_LO, AT_CHROMA_HI, chroma);
        sky += vec3(lab.yz, 1.0) * isSky;
        leaf += vec3(chroma, 0.0, 1.0) * isLeaf;
    }
    vec4 now = vec4(sky.z > 1.0 ? sky.xy / sky.z : vec2(0.0), leaf.z > 1.0 ? leaf.x / leaf.z : 0.065, 1.0);
    return uFrame == 0 ? now : mix(stateAt(0), now, AT_SETTLE);
}
