// flooded-square.glsl — Still water over the ground, mirroring the footage above it.
// Prompt: "flood the square". Phase parameter: position in the clip (0..1).
// selection(): everything below the line where the facades meet the ground, read off the frame once.
// material(): still water. Each pixel shows the plate mirrored about that line, pushed around by ripples that
// get longer and slower toward the camera, darker where the view is steep, with the water's own colour
// underneath. The reflection is the footage, so curtains, birds and clouds move in it.
// The water rises over the first part of the clip: wet stone first, then a mirror.
// Reads flooded-square.state.glsl: the sky's colour and grain and the plate's black, for the water's own colour.
// Sources for the retained library routines (Shader Skills, MIT):
// - shader-skills/skills/shader-art-coding/glsl/common.glsl:
//     TAU
// - shader-skills/skills/shader-art-coding/glsl/hash.glsl:
//     pcgHash, pcg3d, uintToUnit, hash12, hash33
// - shader-skills/skills/shader-art-coding/glsl/noise.glsl:
//     FBM_MAX_OCTAVES, quinticFade, quinticFadeDeriv, latticeGradient, gradientNoiseD, gradientNoise, latticeGradDot, fbm
// - shader-skills/skills/shader-art-coding/glsl/color.glsl:
//     srgbToLinear, linearToSrgb

// --- common.glsl: TAU ---
const float FS_TAU = 6.28318530717959;

// --- hash.glsl: pcgHash, pcg3d, uintToUnit, hash12, hash33 ---
// PCG-style 1D integer hash.
uint fs_pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}
// 3D integer hash, three decorrelated outputs.
uvec3 fs_pcg3d(uvec3 v) {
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
float fs_uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 fs_uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 fs_uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 fs_uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random float in [0,1) for an integer-valued 2D input.
float fs_hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    return fs_uintToUnit(fs_pcgHash(q.x + fs_pcgHash(q.y)));
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 fs_hash33(vec3 p) { return fs_uintToUnit(fs_pcg3d(uvec3(ivec3(floor(p))))); }

// --- noise.glsl: FBM_MAX_OCTAVES, quinticFade, quinticFadeDeriv, latticeGradient, gradientNoiseD, gradientNoise, latticeGradDot, fbm ---
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 fs_quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 fs_quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
// Derivative of quinticFade: 30 t^2 (t - 1)^2.
vec2 fs_quinticFadeDeriv(vec2 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
vec3 fs_quinticFadeDeriv(vec3 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
// Unit gradient for a 2D lattice point.
vec2 fs_latticeGradient(vec2 cell) {
    float a = FS_TAU * fs_hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D gradient (Perlin-style) noise with analytic derivatives. Returns vec3(value, d/dx, d/dy). Gradient noise has less grid-aligned blockiness than value noise. Prefer it for fBm.
vec3 fs_gradientNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = fs_quinticFade(f), du = fs_quinticFadeDeriv(f);
    vec2 ga = fs_latticeGradient(i);
    vec2 gb = fs_latticeGradient(i + vec2(1.0, 0.0));
    vec2 gc = fs_latticeGradient(i + vec2(0.0, 1.0));
    vec2 gd = fs_latticeGradient(i + vec2(1.0, 1.0));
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
float fs_gradientNoise(vec2 p) { return fs_gradientNoiseD(p).x; }
// Dot product of a hashed 3D gradient with the offset to its lattice corner.
float fs_latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = fs_hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}
// 3D gradient noise.
float fs_gradientNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = fs_quinticFade(f);
    return mix(mix(mix(fs_latticeGradDot(i, vec3(0, 0, 0), f), fs_latticeGradDot(i, vec3(1, 0, 0), f), u.x),
                   mix(fs_latticeGradDot(i, vec3(0, 1, 0), f), fs_latticeGradDot(i, vec3(1, 1, 0), f), u.x), u.y),
               mix(mix(fs_latticeGradDot(i, vec3(0, 0, 1), f), fs_latticeGradDot(i, vec3(1, 0, 1), f), u.x),
                   mix(fs_latticeGradDot(i, vec3(0, 1, 1), f), fs_latticeGradDot(i, vec3(1, 1, 1), f), u.x), u.y), u.z);
}
// 3D gradient noise with analytic derivatives. Returns vec4(value, d/dx, d/dy, d/dz); value equals gradientNoise(p). The trilinear blend is expanded as a polynomial in the fade weights, so the gradient is the same blend of the corner gradients plus the chain-rule term of the fade.
vec4 fs_gradientNoiseD(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = fs_quinticFade(f), du = fs_quinticFadeDeriv(f);
    vec3 g000 = fs_hash33(i) * 2.0 - 1.0;
    vec3 g100 = fs_hash33(i + vec3(1, 0, 0)) * 2.0 - 1.0;
    vec3 g010 = fs_hash33(i + vec3(0, 1, 0)) * 2.0 - 1.0;
    vec3 g110 = fs_hash33(i + vec3(1, 1, 0)) * 2.0 - 1.0;
    vec3 g001 = fs_hash33(i + vec3(0, 0, 1)) * 2.0 - 1.0;
    vec3 g101 = fs_hash33(i + vec3(1, 0, 1)) * 2.0 - 1.0;
    vec3 g011 = fs_hash33(i + vec3(0, 1, 1)) * 2.0 - 1.0;
    vec3 g111 = fs_hash33(i + vec3(1, 1, 1)) * 2.0 - 1.0;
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
const int FS_FBM_MAX_OCTAVES = 12;
// Fractional Brownian motion over 2D gradient noise. Each octave is rotated to hide lattice alignment. persistence 0.5 is the classic look (H = 1). Lower is smoother, higher is rougher.
float fs_fbm(vec2 p, int octaves, float lacunarity, float persistence) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FS_FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * fs_gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / norm;
}
// 2D fBm with the usual defaults (lacunarity 2.01 so octave peaks never re-align, persistence 0.5).
float fs_fbm(vec2 p, int octaves) { return fs_fbm(p, octaves, 2.01, 0.5); }
// fBm over 3D gradient noise.
float fs_fbm(vec3 p, int octaves, float lacunarity, float persistence) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FS_FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * fs_gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / norm;
}

// --- color.glsl: srgbToLinear, linearToSrgb ---
// Exact sRGB decode (EOTF): encoded [0,1] -> linear.
vec3 fs_srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
/// @use final output
vec3 fs_linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// --- Flooded square ---
const vec2 FS_PLATE = vec2(1344.0, 768.0);
const float FS_WATERLINE_PX = 597.0;  // where the facades meet the ground, plate pixels from the top
const float FS_RISE_END = 0.45;       // fraction of the clip by which the water is fully in
const float FS_RIPPLE = 0.011;        // displacement of the reflection, p units, at the bottom of the frame
const float FS_REFLECT_FAR = 0.92;    // mirror strength at the far shore (grazing view)
const float FS_REFLECT_NEAR = 0.62;   // and at the bottom of the frame
const float FS_SKY_IN_WATER = 0.045;  // how much of the measured sky the water body scatters back

vec3 fs_plateLod(vec2 uv, float lod) { return fs_srgbToLinear(textureLod(uPlate, uv, lod).rgb); }
float fs_waterlineY() { return uSize.y * (1.0 - FS_WATERLINE_PX / FS_PLATE.y); }   // in fragCoord units

// Surface slope at depth d below the line (0 at the far shore, 1 at the bottom of the frame).
vec2 fs_rippleAt(vec2 fragCoord, float d) {
    float x = (2.0 * fragCoord.x - uSize.x) / uSize.y;
    float persp = 1.0 / (0.10 + d);                                   // far water is compressed toward the line
    vec2 q = vec2(x * (2.2 + 4.5 * persp * 0.25), 3.2 * persp);
    float a = fs_gradientNoise(vec3(q * vec2(1.0, 2.6), 0.55 * uTime));
    float b = fs_gradientNoise(vec3(q * vec2(2.3, 6.0) + 9.0, 0.9 * uTime + 4.0));
    float c = fs_fbm(vec3(q * vec2(0.5, 1.4) - 3.0, 0.25 * uTime), 3, 2.01, 0.5);
    return vec2(0.6 * a + 0.3 * b, a + 0.5 * b + 0.8 * c);
}

// New pixels get the grain measured on the plate, clumped a little like the plate's own.
float fs_grain(vec2 fragCoord, float sigma) {
    vec2 g = fragCoord / 1.7 + float(uFrame) * vec2(37.0, 17.0);
    return sigma * (fs_gradientNoise(g) * 1.6 + (fs_hash12(fragCoord + float(uFrame) * 13.0) - 0.5) * 1.2);
}
// What the water shows where it does not reflect: the plate's own black, plus a little of its sky.
vec3 fs_waterColour() { return stateAt(1).rgb + stateAt(0).rgb * FS_SKY_IN_WATER; }

float fs_rise() { return smoothstep(0.0, FS_RISE_END, uPhase); }

float selection(vec2 uv) {
    vec2 fragCoord = pixel(uv);
    return smoothstep(0.5, -1.5, fragCoord.y - fs_waterlineY());
}

vec3 material(vec2 uv, vec3 src, float phase) {
    vec2 fragCoord = pixel(uv);
    src = fs_srgbToLinear(src);
    float wl = fs_waterlineY();
    float d = clamp((wl - fragCoord.y) / wl, 0.0, 1.0);
    vec2 slope = fs_rippleAt(fragCoord, d);
    float amount = fs_rise();
    // the mirror image, displaced by the surface slope; more with depth, and smeared a little vertically
    vec2 shift = slope * FS_RIPPLE * uSize.y * 0.5 * (0.15 + d) * vec2(0.8, 1.6);
    vec2 m = vec2(fragCoord.x, 2.0 * wl - fragCoord.y) + shift;
    m.y = max(m.y, wl + 1.0);
    vec2 px = 1.0 / uSize;
    float blur = 0.6 + 2.2 * d;
    vec3 refl = 0.5 * fs_plateLod(m * px, blur) + 0.25 * fs_plateLod((m + vec2(0.0, 3.0 + 9.0 * d)) * px, blur + 0.5)
              + 0.25 * fs_plateLod((m - vec2(0.0, 2.0 + 6.0 * d)) * px, blur + 0.5);
    float fres = mix(FS_REFLECT_FAR, FS_REFLECT_NEAR, smoothstep(0.0, 1.0, d));
    vec3 water = fs_waterColour() * (1.0 + 0.6 * slope.y) + refl * fres;
    water *= 1.0 - 0.35 * exp(-d * 60.0);                             // contact shadow under the walls
    // rising: the stone darkens and takes a sheen before the water closes over it
    vec3 wet = src * 0.55 + refl * 0.18;
    float cover = smoothstep(0.25, 0.85, amount + 0.25 * (0.5 - d) + 0.10 * fs_fbm(fragCoord * 0.012, 3));
    // the reflection is read from blurred mips, which have lost the plate's grain: put the measured grain back
    return fs_linearToSrgb(mix(mix(src, wet, smoothstep(0.0, 0.3, amount)), water, cover)) + fs_grain(fragCoord, stateAt(0).a) * cover;
}
