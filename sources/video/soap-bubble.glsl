// soap-bubble.glsl — Thin-film soap bubble drawn over the tracked red balloon.
// Prompt: "turn the balloon into a soap bubble". Phase parameter: position in the clip (0..1), unused here.
// Reads state texel 0 (soap-bubble.state.glsl): the tracked balloon, centre.xy and radius in p-space, and
// texels 1 and 2: the sky's grain, the width of the balloon's edge and the plate's peak luminance.
// selection(): a disc around the tracked centre, wide enough to take the basket with it.
// material(): the sky with the balloon removed, then a soap film over it: a thin-film interference colour that
// drains and swirls, stronger toward the rim; a curved reflection of the sky and the hills; two soft glints.
// Sources for the retained library routines (Shader Skills, MIT):
// - shader-skills/skills/shader-art-coding/glsl/common.glsl:
//     PI, TAU, dot2
// - shader-skills/skills/shader-art-coding/glsl/hash.glsl:
//     pcgHash, pcg3d, uintToUnit, hash12, hash33
// - shader-skills/skills/shader-art-coding/glsl/noise.glsl:
//     FBM_MAX_OCTAVES, quinticFade, quinticFadeDeriv, latticeGradient, gradientNoiseD, gradientNoise, latticeGradDot, fbm
// - shader-skills/skills/shader-art-coding/glsl/post.glsl:
//     fillAA, strokeAA
// - shader-skills/skills/shader-art-coding/glsl/color.glsl:
//     srgbToLinear, linearToSrgb

// --- common.glsl: PI, TAU, dot2 ---
const float SB_PI  = 3.14159265358979;
const float SB_TAU = 6.28318530717959;
// Squared length.
float sb_dot2(vec2 v) { return dot(v, v); }
float sb_dot2(vec3 v) { return dot(v, v); }

// --- hash.glsl: pcgHash, pcg3d, uintToUnit, hash12, hash33 ---
// PCG-style 1D integer hash.
uint sb_pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}
// 3D integer hash, three decorrelated outputs.
uvec3 sb_pcg3d(uvec3 v) {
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
float sb_uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 sb_uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 sb_uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 sb_uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random float in [0,1) for an integer-valued 2D input.
float sb_hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    return sb_uintToUnit(sb_pcgHash(q.x + sb_pcgHash(q.y)));
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 sb_hash33(vec3 p) { return sb_uintToUnit(sb_pcg3d(uvec3(ivec3(floor(p))))); }

// --- noise.glsl: FBM_MAX_OCTAVES, quinticFade, quinticFadeDeriv, latticeGradient, gradientNoiseD, gradientNoise, latticeGradDot, fbm ---
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 sb_quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 sb_quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
// Derivative of quinticFade: 30 t^2 (t - 1)^2.
vec2 sb_quinticFadeDeriv(vec2 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
vec3 sb_quinticFadeDeriv(vec3 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
// Unit gradient for a 2D lattice point.
vec2 sb_latticeGradient(vec2 cell) {
    float a = SB_TAU * sb_hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D gradient (Perlin-style) noise with analytic derivatives. Returns vec3(value, d/dx, d/dy). Gradient noise has less grid-aligned blockiness than value noise. Prefer it for fBm.
vec3 sb_gradientNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = sb_quinticFade(f), du = sb_quinticFadeDeriv(f);
    vec2 ga = sb_latticeGradient(i);
    vec2 gb = sb_latticeGradient(i + vec2(1.0, 0.0));
    vec2 gc = sb_latticeGradient(i + vec2(0.0, 1.0));
    vec2 gd = sb_latticeGradient(i + vec2(1.0, 1.0));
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
float sb_gradientNoise(vec2 p) { return sb_gradientNoiseD(p).x; }
// Dot product of a hashed 3D gradient with the offset to its lattice corner.
float sb_latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = sb_hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}
// 3D gradient noise.
float sb_gradientNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = sb_quinticFade(f);
    return mix(mix(mix(sb_latticeGradDot(i, vec3(0, 0, 0), f), sb_latticeGradDot(i, vec3(1, 0, 0), f), u.x),
                   mix(sb_latticeGradDot(i, vec3(0, 1, 0), f), sb_latticeGradDot(i, vec3(1, 1, 0), f), u.x), u.y),
               mix(mix(sb_latticeGradDot(i, vec3(0, 0, 1), f), sb_latticeGradDot(i, vec3(1, 0, 1), f), u.x),
                   mix(sb_latticeGradDot(i, vec3(0, 1, 1), f), sb_latticeGradDot(i, vec3(1, 1, 1), f), u.x), u.y), u.z);
}
// 3D gradient noise with analytic derivatives. Returns vec4(value, d/dx, d/dy, d/dz); value equals gradientNoise(p). The trilinear blend is expanded as a polynomial in the fade weights, so the gradient is the same blend of the corner gradients plus the chain-rule term of the fade.
vec4 sb_gradientNoiseD(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = sb_quinticFade(f), du = sb_quinticFadeDeriv(f);
    vec3 g000 = sb_hash33(i) * 2.0 - 1.0;
    vec3 g100 = sb_hash33(i + vec3(1, 0, 0)) * 2.0 - 1.0;
    vec3 g010 = sb_hash33(i + vec3(0, 1, 0)) * 2.0 - 1.0;
    vec3 g110 = sb_hash33(i + vec3(1, 1, 0)) * 2.0 - 1.0;
    vec3 g001 = sb_hash33(i + vec3(0, 0, 1)) * 2.0 - 1.0;
    vec3 g101 = sb_hash33(i + vec3(1, 0, 1)) * 2.0 - 1.0;
    vec3 g011 = sb_hash33(i + vec3(0, 1, 1)) * 2.0 - 1.0;
    vec3 g111 = sb_hash33(i + vec3(1, 1, 1)) * 2.0 - 1.0;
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
const int SB_FBM_MAX_OCTAVES = 12;
// Fractional Brownian motion over 2D gradient noise. Each octave is rotated to hide lattice alignment. persistence 0.5 is the classic look (H = 1). Lower is smoother, higher is rougher.
float sb_fbm(vec2 p, int octaves, float lacunarity, float persistence) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < SB_FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * sb_gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / norm;
}
// 2D fBm with the usual defaults (lacunarity 2.01 so octave peaks never re-align, persistence 0.5).
float sb_fbm(vec2 p, int octaves) { return sb_fbm(p, octaves, 2.01, 0.5); }
// fBm over 3D gradient noise.
float sb_fbm(vec3 p, int octaves, float lacunarity, float persistence) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < SB_FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * sb_gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / norm;
}

// --- post.glsl: fillAA, strokeAA ---
// Antialiased fill of a 2D SDF: 1 inside, 0 outside, box-filtered across one pixel. Uses screen derivatives, so call it outside non-uniform branches and loops. For a fixed pixel size use fillAA(d, px).
float sb_fillAA(float d) {
    float w = length(vec2(dFdx(d), dFdy(d)));
    return clamp(0.5 - d / max(w, 1e-6), 0.0, 1.0);
}
// Antialiased fill with an explicit pixel size px (e.g. 2.0 / iResolution.y for the standard uv). Safe in loops and branches.
float sb_fillAA(float d, float px) { return clamp(0.5 - d / px, 0.0, 1.0); }
// Antialiased stroke of half-width hw around the zero line of a 2D SDF.
float sb_strokeAA(float d, float hw, float px) { return sb_fillAA(abs(d) - hw, px); }

// --- color.glsl: srgbToLinear, linearToSrgb ---
// Exact sRGB decode (EOTF): encoded [0,1] -> linear.
vec3 sb_srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
/// @use final output
vec3 sb_linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// --- Soap bubble ---
const float SB_ERASE = 1.90;        // radius of the erased that removes balloon and basket, in balloon radii
const float SB_BUBBLE = 1.18;       // bubble radius in balloon radii
const float SB_FILM_NM_TOP = 140.0; // film thickness at the top of the bubble, nanometres (it drains downward)
const float SB_FILM_NM_BOTTOM = 720.0;
const float SB_FILM_INDEX = 1.33;   // soapy water
const float SB_WOBBLE = 0.018;      // how much the outline breathes

vec3 sb_plate(vec2 p) {
    vec2 uv = vec2(p.x * uSize.y / uSize.x, p.y) * 0.5 + 0.5;
    return sb_srgbToLinear(texture(uPlate, uv).rgb);
}
vec3 sb_plateLod(vec2 p, float lod) {
    vec2 uv = vec2(p.x * uSize.y / uSize.x, p.y) * 0.5 + 0.5;
    return sb_srgbToLinear(textureLod(uPlate, uv, lod).rgb);
}

// Plate with the balloon removed: inside the erased, interpolate from a ring just outside it.
vec3 sb_cleanPlate(vec2 p, vec2 centre, float radius) {
    vec2 q = p - centre;
    float inside = 1.0 - smoothstep(radius * 1.03, radius * 1.30, length(q));
    if (inside <= 0.0) return sb_plate(p);
    vec3 acc = vec3(0.0);
    float wsum = 0.0;
    for (int k = 0; k < 16; k++) {
        float a = SB_TAU * (float(k) + 0.5) / 16.0;
        vec2 ring = radius * 1.28 * vec2(cos(a), sin(a));
        float w = 1.0 / (sb_dot2(q - ring) + 0.004 * radius * radius);
        w *= w;
        acc += w * sb_plateLod(centre + ring, 4.0);
        wsum += w;
    }
    return mix(sb_plate(p), acc / wsum, inside);
}

// New pixels get the grain measured on the plate, clumped a little like the plate's own.
float sb_grain(vec2 fragCoord, float sigma) {
    vec2 g = fragCoord / 1.7 + float(uFrame) * vec2(37.0, 17.0);
    return sigma * (sb_gradientNoise(g) * 1.6 + (sb_hash12(fragCoord + float(uFrame) * 13.0) - 0.5) * 1.2);
}
float sb_edgePx() { return clamp(stateAt(2).x, 1.0, 3.0); }   // how soft the camera drew the balloon's edge
float sb_peak() { return clamp(stateAt(1).r, 0.2, 1.0); }      // the plate's own white

vec3 sb_tracked() {
    vec4 s = stateAt(0);
    return vec3(s.xy, max(s.z, 1e-3));
}

float selection(vec2 uv) {
    vec2 fragCoord = pixel(uv);
    vec2 p = (2.0 * fragCoord - uSize) / uSize.y;
    vec3 t = sb_tracked();
    return 1.0 - smoothstep(1.30 * SB_ERASE, 1.34 * SB_ERASE, length(p - t.xy) / t.z);
}

// Two-beam interference of a thin film in air, at three wavelengths.
vec3 sb_filmColor(float nm, float cosTheta) {
    float inside = sqrt(1.0 - (1.0 - cosTheta * cosTheta) / (SB_FILM_INDEX * SB_FILM_INDEX));
    vec3 phase = 4.0 * SB_PI * SB_FILM_INDEX * nm * inside / vec3(650.0, 532.0, 450.0);
    return 0.5 - 0.5 * cos(phase);
}

vec3 material(vec2 uv, vec3 src, float phase) {
    vec2 fragCoord = pixel(uv);
    src = sb_srgbToLinear(src);
    vec2 p = (2.0 * fragCoord - uSize) / uSize.y;
    float px = 2.0 / uSize.y;
    vec3 t = sb_tracked();
    vec2 q = (p - t.xy) / (t.z * SB_BUBBLE);
    float ang = atan(q.y, q.x);
    q /= 1.0 + SB_WOBBLE * sin(3.0 * ang + 2.1 * uTime) + 0.6 * SB_WOBBLE * sin(5.0 * ang - 3.3 * uTime);
    float r = length(q);
    float edge = sb_edgePx() * px / (t.z * SB_BUBBLE);        // the bubble's rim is as soft as the balloon's was
    float disc = 1.0 - smoothstep(1.0 - edge, 1.0 + edge, r);

    vec3 behind = sb_cleanPlate(p, t.xy, t.z * SB_ERASE);
    // the erased erased is interpolated from blurred sky, so it has lost the plate's grain: put the measured grain back
    float erased = 1.0 - smoothstep(SB_ERASE * 1.03, SB_ERASE * 1.30, length(p - t.xy) / t.z);
    float grain = sb_grain(fragCoord, stateAt(1).a);
    behind = mix(src, behind, smoothstep(0.0, 0.02, erased));            // outside the patch the plate itself, untouched
    if (disc <= 0.0) return sb_linearToSrgb(behind) + grain * erased;

    vec3 n = vec3(q, sqrt(max(1.0 - r * r, 0.0)));
    // a bubble barely bends what is behind it; only near the rim does the view shift
    vec3 through = sb_cleanPlate(p - n.xy * 0.035 * pow(r, 4.0), t.xy, t.z * SB_ERASE);

    // the film drains: thin at the top, thick at the bottom, stirred by slow convection
    float swirl = sb_fbm(q * 2.2 + vec2(0.07 * uTime, -0.11 * uTime), 4) + 0.4 * sb_fbm(q * 6.0 - 0.05 * uTime, 3);
    float nm = mix(SB_FILM_NM_BOTTOM, SB_FILM_NM_TOP, 0.5 + 0.5 * n.y) + 150.0 * swirl;
    vec3 film = sb_filmColor(nm, n.z);

    // reflection: up-facing film sees the sky, down-facing film sees the hills, squeezed toward the rim
    vec3 dir = reflect(vec3(0.0, 0.0, -1.0), n);
    vec2 envAt = vec2(t.x + 1.3 * dir.x, mix(-0.75, 0.85, 0.5 + 0.5 * dir.y));
    vec3 env = sb_plateLod(envAt, 3.5);
    // the film must not reflect the balloon it replaces: near the erased patch, reflect the cleaned plate instead
    float nearPatch = 1.0 - smoothstep(SB_ERASE, 1.6 * SB_ERASE, length(envAt - t.xy) / t.z);
    env = mix(env, sb_cleanPlate(envAt, t.xy, t.z * SB_ERASE), nearPatch);
    float fres = 0.05 + 0.95 * pow(1.0 - n.z, 2.2);

    vec3 col = through * (1.0 - 0.55 * fres) + env * mix(vec3(1.0), 2.2 * film, 0.75) * fres * 1.25;
    col += film * 0.05 * (1.0 - fres);                                   // faint colour across the face
    // two soft glints from the bright sky, one on the near skin and its twin on the far one
    col += vec3(1.0, 0.98, 0.95) * 0.8 * sb_peak() * exp(-sb_dot2(q - vec2(-0.42, 0.48)) / 0.012);
    col += vec3(1.0, 0.98, 0.95) * 0.3 * sb_peak() * exp(-sb_dot2(q - vec2(0.36, -0.44)) / 0.02);
    return sb_linearToSrgb(mix(behind, min(col, vec3(sb_peak())), disc)) + grain * max(erased, disc);
}
