// autumn-tree.glsl — Autumn foliage on a green tree, spreading through the crown in patches.
// Prompt: "turn the tree to autumn". Phase parameter: position in the clip (0..1).
// selection(): the foliage, keyed in Oklab as yellow-green with more chroma than the stone around it. A blurred
// copy of the key marks the crown, and inside it the dark, nearly colourless leaves are taken too. The key
// follows the leaves as they move.
// material(): each leaf keeps its own lightness and gets an autumn hue: yellow where it is bright, orange to
// red where it is dark, varied in clumps. The change spreads through the crown in patches over the clip.
// Reads autumn-tree.state.glsl: the cast of the light and the chroma of the green leaves, measured on the plate.
// Sources for the retained library routines (Shader Skills, MIT):
// - shader-skills/skills/shader-art-coding/glsl/common.glsl:
//     TAU
// - shader-skills/skills/shader-art-coding/glsl/hash.glsl:
//     pcgHash, pcg3d, uintToUnit, hash12, hash33
// - shader-skills/skills/shader-art-coding/glsl/noise.glsl:
//     FBM_MAX_OCTAVES, quinticFade, quinticFadeDeriv, latticeGradient, gradientNoiseD, gradientNoise, latticeGradDot, fbm
// - shader-skills/skills/shader-art-coding/glsl/color.glsl:
//     srgbToLinear, linearSrgbToOklab, oklabToLinearSrgb, linearToSrgb

// --- common.glsl: TAU ---
const float AT_TAU = 6.28318530717959;

// --- hash.glsl: pcgHash, pcg3d, uintToUnit, hash12, hash33 ---
// PCG-style 1D integer hash.
uint at_pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}
// 3D integer hash, three decorrelated outputs.
uvec3 at_pcg3d(uvec3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}
// Map a uint to [0,1) using the top 24 bits, so the result can never round up to 1.0.
float at_uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 at_uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 at_uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 at_uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random float in [0,1) for an integer-valued 2D input.
float at_hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    return at_uintToUnit(at_pcgHash(q.x + at_pcgHash(q.y)));
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 at_hash33(vec3 p) { return at_uintToUnit(at_pcg3d(uvec3(ivec3(floor(p))))); }

// --- noise.glsl: FBM_MAX_OCTAVES, quinticFade, quinticFadeDeriv, latticeGradient, gradientNoiseD, gradientNoise, latticeGradDot, fbm ---
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 at_quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 at_quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
// Derivative of quinticFade: 30 t^2 (t - 1)^2.
vec2 at_quinticFadeDeriv(vec2 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
vec3 at_quinticFadeDeriv(vec3 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
// Unit gradient for a 2D lattice point.
vec2 at_latticeGradient(vec2 cell) {
    float a = AT_TAU * at_hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D gradient (Perlin-style) noise with analytic derivatives. Returns vec3(value, d/dx, d/dy). Gradient noise has less grid-aligned blockiness than value noise. Prefer it for fBm.
vec3 at_gradientNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = at_quinticFade(f), du = at_quinticFadeDeriv(f);
    vec2 ga = at_latticeGradient(i);
    vec2 gb = at_latticeGradient(i + vec2(1.0, 0.0));
    vec2 gc = at_latticeGradient(i + vec2(0.0, 1.0));
    vec2 gd = at_latticeGradient(i + vec2(1.0, 1.0));
    float va = dot(ga, f);
    float vb = dot(gb, f - vec2(1.0, 0.0));
    float vc = dot(gc, f - vec2(0.0, 1.0));
    float vd = dot(gd, f - vec2(1.0, 1.0));
    float k = va - vb - vc + vd;
    float value = va + u.x * (vb - va) + u.y * (vc - va) + u.x * u.y * k;
    vec2 deriv = ga + u.x * (gb - ga) + u.y * (gc - ga) + u.x * u.y * (ga - gb - gc + gd)
               + du * (vec2(vb - va, vc - va) + u.yx * k);
    return vec3(value, deriv);
}
// 2D gradient noise.
float at_gradientNoise(vec2 p) { return at_gradientNoiseD(p).x; }
// Dot product of a hashed 3D gradient with the offset to its lattice corner.
float at_latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = at_hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}
// 3D gradient noise.
float at_gradientNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = at_quinticFade(f);
    return mix(mix(mix(at_latticeGradDot(i, vec3(0, 0, 0), f), at_latticeGradDot(i, vec3(1, 0, 0), f), u.x),
                   mix(at_latticeGradDot(i, vec3(0, 1, 0), f), at_latticeGradDot(i, vec3(1, 1, 0), f), u.x), u.y),
               mix(mix(at_latticeGradDot(i, vec3(0, 0, 1), f), at_latticeGradDot(i, vec3(1, 0, 1), f), u.x),
                   mix(at_latticeGradDot(i, vec3(0, 1, 1), f), at_latticeGradDot(i, vec3(1, 1, 1), f), u.x), u.y), u.z);
}
// 3D gradient noise with analytic derivatives. Returns vec4(value, d/dx, d/dy, d/dz); value equals gradientNoise(p). The trilinear blend is expanded as a polynomial in the fade weights, so the gradient is the same blend of the corner gradients plus the chain-rule term of the fade.
vec4 at_gradientNoiseD(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = at_quinticFade(f), du = at_quinticFadeDeriv(f);
    vec3 g000 = at_hash33(i) * 2.0 - 1.0;
    vec3 g100 = at_hash33(i + vec3(1, 0, 0)) * 2.0 - 1.0;
    vec3 g010 = at_hash33(i + vec3(0, 1, 0)) * 2.0 - 1.0;
    vec3 g110 = at_hash33(i + vec3(1, 1, 0)) * 2.0 - 1.0;
    vec3 g001 = at_hash33(i + vec3(0, 0, 1)) * 2.0 - 1.0;
    vec3 g101 = at_hash33(i + vec3(1, 0, 1)) * 2.0 - 1.0;
    vec3 g011 = at_hash33(i + vec3(0, 1, 1)) * 2.0 - 1.0;
    vec3 g111 = at_hash33(i + vec3(1, 1, 1)) * 2.0 - 1.0;
    float v000 = dot(g000, f);
    float v100 = dot(g100, f - vec3(1, 0, 0));
    float v010 = dot(g010, f - vec3(0, 1, 0));
    float v110 = dot(g110, f - vec3(1, 1, 0));
    float v001 = dot(g001, f - vec3(0, 0, 1));
    float v101 = dot(g101, f - vec3(1, 0, 1));
    float v011 = dot(g011, f - vec3(0, 1, 1));
    float v111 = dot(g111, f - vec3(1, 1, 1));
    // value = v000 + kx u.x + ky u.y + kz u.z + kxy u.x u.y + kyz u.y u.z + kzx u.z u.x + kxyz u.x u.y u.z
    float kx = v100 - v000, ky = v010 - v000, kz = v001 - v000;
    float kxy = v000 - v100 - v010 + v110;
    float kyz = v000 - v010 - v001 + v011;
    float kzx = v000 - v100 - v001 + v101;
    float kxyz = -v000 + v100 + v010 - v110 + v001 - v101 - v011 + v111;
    float value = v000 + kx * u.x + ky * u.y + kz * u.z
                + kxy * u.x * u.y + kyz * u.y * u.z + kzx * u.z * u.x + kxyz * u.x * u.y * u.z;
    vec3 grad = g000 + (g100 - g000) * u.x + (g010 - g000) * u.y + (g001 - g000) * u.z
              + (g000 - g100 - g010 + g110) * u.x * u.y
              + (g000 - g010 - g001 + g011) * u.y * u.z
              + (g000 - g100 - g001 + g101) * u.z * u.x
              + (-g000 + g100 + g010 - g110 + g001 - g101 - g011 + g111) * u.x * u.y * u.z
              + du * vec3(kx + kxy * u.y + kzx * u.z + kxyz * u.y * u.z,
                          ky + kxy * u.x + kyz * u.z + kxyz * u.x * u.z,
                          kz + kyz * u.y + kzx * u.x + kxyz * u.x * u.y);
    return vec4(value, grad);
}
const int AT_FBM_MAX_OCTAVES = 12;
// Fractional Brownian motion over 2D gradient noise. Each octave is rotated to hide lattice alignment. persistence 0.5 is the classic look (H = 1). Lower is smoother, higher is rougher.
float at_fbm(vec2 p, int octaves, float lacunarity, float persistence) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < AT_FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * at_gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / norm;
}
// 2D fBm with the usual defaults (lacunarity 2.01 so octave peaks never re-align, persistence 0.5).
float at_fbm(vec2 p, int octaves) { return at_fbm(p, octaves, 2.01, 0.5); }
// fBm over 3D gradient noise.
float at_fbm(vec3 p, int octaves, float lacunarity, float persistence) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < AT_FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * at_gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / norm;
}

// --- color.glsl: srgbToLinear, linearSrgbToOklab, oklabToLinearSrgb, linearToSrgb ---
// Exact sRGB decode (EOTF): encoded [0,1] -> linear.
vec3 at_srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
// Linear sRGB -> Oklab (L in [0,1], a/b around [-0.4, 0.4]). Matrices from Bjorn Ottosson (public domain / MIT).
vec3 at_linearSrgbToOklab(vec3 c) {
    vec3 lms = c * mat3(0.4122214708, 0.5363325363, 0.0514459929,
                        0.2119034982, 0.6806995451, 0.1073969566,
                        0.0883024619, 0.2817188376, 0.6299787005);
    lms = sign(lms) * pow(abs(lms), vec3(1.0 / 3.0));
    return lms * mat3(0.2104542553, 0.7936177850, -0.0040720468,
                      1.9779984951, -2.4285922050, 0.4505937099,
                      0.0259040371, 0.7827717662, -0.8086757660);
}
// Oklab -> linear sRGB. The result can fall outside [0,1] for saturated colors, so clamp after tonemapping.
vec3 at_oklabToLinearSrgb(vec3 lab) {
    vec3 lms = lab * mat3(1.0, 0.3963377774, 0.2158037573,
                          1.0, -0.1055613458, -0.0638541728,
                          1.0, -0.0894841775, -1.2914855480);
    lms = lms * lms * lms;
    return lms * mat3(4.0767416621, -3.3077115913, 0.2309699292,
                      -1.2684380046, 2.6097574011, -0.3413193965,
                      -0.0041960863, -0.7034186147, 1.7076147010);
}
/// @use final output
vec3 at_linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// --- Autumn tree ---
const float AT_HUE_CENTRE = 2.05;     // Oklab hue of the leaves, radians
const float AT_HUE_WIDTH = 0.55;
const float AT_CHROMA_LO = 0.034;     // stone and cobbles below, leaves above
const float AT_CHROMA_HI = 0.050;
const float AT_HUE_YELLOW = 1.52;     // autumn hues: bright leaves
const float AT_HUE_RED = 0.88;        // and dark ones
const float AT_CHROMA_GAIN = 1.5;
const float AT_CHROMA_FLOOR = 1.0;    // dull leaves are lifted to this multiple of the measured leaf chroma
const float AT_CHROMA_CEIL = 2.4;     // and none goes beyond this multiple
const float AT_TURN_END = 0.78;       // fraction of the clip by which the whole crown has turned

vec3 at_plateLod(vec2 uv, float lod) { return at_srgbToLinear(textureLod(uPlate, uv, lod).rgb); }

float at_leafKey(vec3 lab, float lo, float hi) {
    float hue = atan(lab.z, lab.y);
    float inHue = 1.0 - smoothstep(AT_HUE_WIDTH * 0.7, AT_HUE_WIDTH, abs(hue - AT_HUE_CENTRE));
    return inHue * smoothstep(lo, hi, length(lab.yz));
}

// 1 inside the crown, from a blurred copy of the key.
float at_crown(vec2 uv) {
    float k = at_leafKey(at_linearSrgbToOklab(at_plateLod(uv, 4.5)), 0.022, 0.040);
    return smoothstep(0.35, 0.9, k);
}

// How far this leaf has turned, 0 to 1. Patches turn at different times.
float at_turned(vec2 fragCoord) {
    vec2 p = (2.0 * fragCoord - uSize) / uSize.y;
    float when = 0.5 + 0.5 * at_fbm(p * 2.6 + 3.0, 4) + 0.10 * at_gradientNoise(p * 26.0);   // 0..1, this patch's turn
    float clock = uPhase / AT_TURN_END;
    return smoothstep(0.0, 0.22, clock * 1.25 - when * 1.0 - 0.02);
}

float selection(vec2 uv) {
    vec2 fragCoord = pixel(uv);
    vec2 st = fragCoord / uSize;
    vec3 lab = at_linearSrgbToOklab(at_plateLod(st, 0.0));
    float c = at_crown(st);
    if (c <= 0.0) return 0.0;
    float coloured = at_leafKey(lab, AT_CHROMA_LO, AT_CHROMA_HI);
    float dark = (1.0 - smoothstep(0.30, 0.45, lab.x)) * smoothstep(0.6, 1.0, c);   // shaded leaves deep in the crown
    return c * max(coloured, dark) * at_turned(fragCoord);
}

vec3 material(vec2 uv, vec3 src, float phase) {
    vec2 fragCoord = pixel(uv);
    src = at_srgbToLinear(src);
    vec2 p = (2.0 * fragCoord - uSize) / uSize.y;
    vec3 lab = at_linearSrgbToOklab(src);
    float chroma = length(lab.yz);
    float clump = 0.5 + 0.5 * at_fbm(p * 5.0 - 7.0, 3);                 // neighbouring branches share a colour
    float fine = 0.5 + 0.5 * at_gradientNoise(p * 60.0 + 11.0);         // leaf to leaf
    float warm = clamp(0.80 - 1.05 * smoothstep(0.28, 0.75, lab.x) + 1.5 * (clump - 0.5) + 0.35 * (fine - 0.5), 0.0, 1.0);
    float hue = mix(AT_HUE_YELLOW, AT_HUE_RED, warm);
    // saturation is scaled from the green being replaced, as the state pass measured it on this plate
    vec4 plate = stateAt(0);
    float c = max(chroma * AT_CHROMA_GAIN, AT_CHROMA_FLOOR * plate.z * smoothstep(0.12, 0.35, lab.x));
    c = min(c * mix(1.0, 1.15, warm), AT_CHROMA_CEIL * plate.z);
    float L = lab.x * mix(1.04, 0.90, warm);                         // red leaves read darker than yellow ones
    // the new colour sits under the same light: add the cast measured on the overcast sky, as much as the leaf is lit
    vec2 ab = c * vec2(cos(hue), sin(hue)) + plate.xy * L;
    return at_linearToSrgb(max(at_oklabToLinearSrgb(vec3(L, ab)), 0.0));
}
