// aurora.glsl — Aurora curtains behind the tree line and their reflection in the lake.
// Prompt: "add an aurora". Phase parameter: position in the clip (0..1), unused here.
// selection(): the sky and its mirror image in the lake, keyed by brightness against the black tree line,
// wherever the aurora has light. material(): the plate plus curtains of light: folded bands with a sharp lower
// edge, fine vertical rays, green below and violet above, drifting slowly. Under the waterline the same
// curtains are looked up mirrored and broken by ripples, so the lake reflects them.
// Because the key excludes the silhouettes, the curtains sit behind the trees without any masking by hand.
// Reads aurora.state.glsl: the softness of the tree line and the sky's peak, so the light is drawn like the plate.
// Sources for the retained library routines (Shader Skills, MIT):
// - shader-skills/skills/shader-art-coding/glsl/common.glsl:
//     TAU
// - shader-skills/skills/shader-art-coding/glsl/hash.glsl:
//     pcgHash, pcg3d, uintToUnit, hash12, hash33
// - shader-skills/skills/shader-art-coding/glsl/noise.glsl:
//     FBM_MAX_OCTAVES, quinticFade, quinticFadeDeriv, latticeGradient, gradientNoiseD, gradientNoise, latticeGradDot, fbm
// - shader-skills/skills/shader-art-coding/glsl/color.glsl:
//     srgbToLinear, luminance, linearToSrgb

// --- common.glsl: TAU ---
const float AU_TAU = 6.28318530717959;

// --- hash.glsl: pcgHash, pcg3d, uintToUnit, hash12, hash33 ---
// PCG-style 1D integer hash.
uint au_pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}
// 3D integer hash, three decorrelated outputs.
uvec3 au_pcg3d(uvec3 v) {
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
float au_uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 au_uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 au_uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 au_uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random float in [0,1) for an integer-valued 2D input.
float au_hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    return au_uintToUnit(au_pcgHash(q.x + au_pcgHash(q.y)));
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 au_hash33(vec3 p) { return au_uintToUnit(au_pcg3d(uvec3(ivec3(floor(p))))); }

// --- noise.glsl: FBM_MAX_OCTAVES, quinticFade, quinticFadeDeriv, latticeGradient, gradientNoiseD, gradientNoise, latticeGradDot, fbm ---
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 au_quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 au_quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
// Derivative of quinticFade: 30 t^2 (t - 1)^2.
vec2 au_quinticFadeDeriv(vec2 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
vec3 au_quinticFadeDeriv(vec3 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
// Unit gradient for a 2D lattice point.
vec2 au_latticeGradient(vec2 cell) {
    float a = AU_TAU * au_hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D gradient (Perlin-style) noise with analytic derivatives. Returns vec3(value, d/dx, d/dy). Gradient noise has less grid-aligned blockiness than value noise. Prefer it for fBm.
vec3 au_gradientNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = au_quinticFade(f), du = au_quinticFadeDeriv(f);
    vec2 ga = au_latticeGradient(i);
    vec2 gb = au_latticeGradient(i + vec2(1.0, 0.0));
    vec2 gc = au_latticeGradient(i + vec2(0.0, 1.0));
    vec2 gd = au_latticeGradient(i + vec2(1.0, 1.0));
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
float au_gradientNoise(vec2 p) { return au_gradientNoiseD(p).x; }
// Dot product of a hashed 3D gradient with the offset to its lattice corner.
float au_latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = au_hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}
// 3D gradient noise.
float au_gradientNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = au_quinticFade(f);
    return mix(mix(mix(au_latticeGradDot(i, vec3(0, 0, 0), f), au_latticeGradDot(i, vec3(1, 0, 0), f), u.x),
                   mix(au_latticeGradDot(i, vec3(0, 1, 0), f), au_latticeGradDot(i, vec3(1, 1, 0), f), u.x), u.y),
               mix(mix(au_latticeGradDot(i, vec3(0, 0, 1), f), au_latticeGradDot(i, vec3(1, 0, 1), f), u.x),
                   mix(au_latticeGradDot(i, vec3(0, 1, 1), f), au_latticeGradDot(i, vec3(1, 1, 1), f), u.x), u.y), u.z);
}
// 3D gradient noise with analytic derivatives. Returns vec4(value, d/dx, d/dy, d/dz); value equals gradientNoise(p). The trilinear blend is expanded as a polynomial in the fade weights, so the gradient is the same blend of the corner gradients plus the chain-rule term of the fade.
vec4 au_gradientNoiseD(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = au_quinticFade(f), du = au_quinticFadeDeriv(f);
    vec3 g000 = au_hash33(i) * 2.0 - 1.0;
    vec3 g100 = au_hash33(i + vec3(1, 0, 0)) * 2.0 - 1.0;
    vec3 g010 = au_hash33(i + vec3(0, 1, 0)) * 2.0 - 1.0;
    vec3 g110 = au_hash33(i + vec3(1, 1, 0)) * 2.0 - 1.0;
    vec3 g001 = au_hash33(i + vec3(0, 0, 1)) * 2.0 - 1.0;
    vec3 g101 = au_hash33(i + vec3(1, 0, 1)) * 2.0 - 1.0;
    vec3 g011 = au_hash33(i + vec3(0, 1, 1)) * 2.0 - 1.0;
    vec3 g111 = au_hash33(i + vec3(1, 1, 1)) * 2.0 - 1.0;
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
const int AU_FBM_MAX_OCTAVES = 12;
// Fractional Brownian motion over 2D gradient noise. Each octave is rotated to hide lattice alignment. persistence 0.5 is the classic look (H = 1). Lower is smoother, higher is rougher.
float au_fbm(vec2 p, int octaves, float lacunarity, float persistence) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < AU_FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * au_gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / norm;
}
// 2D fBm with the usual defaults (lacunarity 2.01 so octave peaks never re-align, persistence 0.5).
float au_fbm(vec2 p, int octaves) { return au_fbm(p, octaves, 2.01, 0.5); }
// fBm over 3D gradient noise.
float au_fbm(vec3 p, int octaves, float lacunarity, float persistence) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < AU_FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * au_gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / norm;
}

// --- color.glsl: srgbToLinear, luminance, linearToSrgb ---
// Exact sRGB decode (EOTF): encoded [0,1] -> linear.
vec3 au_srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
// Relative luminance of linear Rec.709 / sRGB color.
float au_luminance(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
/// @use final output
vec3 au_linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// --- Aurora ---
const vec2 AU_PLATE = vec2(1344.0, 768.0);
const float AU_WATERLINE_PX = 392.0;  // mirror axis of the lake, plate pixels from the top
const float AU_SKY_LO = 0.004;        // linear luminance: silhouettes below, sky and water above
const float AU_SKY_HI = 0.020;
const float AU_BRIGHTNESS = 0.85;
const float AU_HEADROOM = 5.0;        // the aurora may reach this multiple of the sky's measured peak
const float AU_REFLECTION = 0.55;     // how much of the aurora the water returns
const vec3 AU_GREEN = vec3(0.10, 1.00, 0.42);
const vec3 AU_VIOLET = vec3(0.55, 0.16, 0.95);

vec3 au_plateLod(vec2 uv, float lod) { return au_srgbToLinear(textureLod(uPlate, uv, lod).rgb); }

float au_skyKey(vec2 uv) {
    float sharp = smoothstep(AU_SKY_LO, AU_SKY_HI, au_luminance(au_plateLod(uv, 0.0)));
    return sharp * smoothstep(AU_SKY_LO, AU_SKY_HI, au_luminance(au_plateLod(uv, 1.5)));
}

// Light of the curtains at sky position s (x in p units, y = height above the waterline in p units).
vec3 au_curtains(vec2 s) {
    vec3 sum = vec3(0.0);
    for (int k = 0; k < 3; k++) {
        float fk = float(k);
        // the fold line of this curtain: a slow meander that drifts sideways
        float base = 0.30 + 0.20 * fk;
        float fold = base + 0.13 * au_fbm(vec2(s.x * 0.9 + fk * 7.0 + 0.045 * uTime, 0.03 * uTime + fk), 3)
                          + 0.035 * sin(s.x * 5.0 + fk * 2.0 + 0.25 * uTime);
        float h = s.y - fold;                                    // height above the curtain's lower edge
        float body = smoothstep(-0.012, 0.02, h) * exp(-max(h, 0.0) / (0.20 + 0.06 * fk));
        // rays: fine vertical streaks that shimmer along the fold
        float along = s.x * 26.0 + 3.0 * au_fbm(vec2(s.x * 2.0 + fk * 3.0, 0.11 * uTime), 3);
        float rays = 0.45 + 0.55 * pow(0.5 + 0.5 * au_gradientNoise(vec2(along, 0.55 * uTime + fk * 5.0)), 2.0);
        float patches = smoothstep(-0.25, 0.45, au_fbm(vec2(s.x * 0.7 - 0.03 * uTime + fk * 4.0, fk), 3));
        vec3 colour = mix(AU_GREEN, AU_VIOLET, smoothstep(0.05, 0.38, h));
        sum += colour * body * rays * patches * (1.0 - 0.22 * fk);
    }
    return sum * smoothstep(0.02, 0.16, s.y);                    // nothing right at the horizon
}

// The aurora's light arriving at this pixel, before the key.
vec3 au_auroraAt(vec2 fragCoord) {
    vec2 p = (2.0 * fragCoord - uSize) / uSize.y;
    float waterline = (AU_PLATE.y - 2.0 * AU_WATERLINE_PX) / AU_PLATE.y;
    float h = p.y - waterline;
    if (h >= 0.0) return AU_BRIGHTNESS * au_curtains(vec2(p.x, h));
    // in the lake: the mirrored sky, pushed around by ripples that grow toward the camera
    float depth = -h;
    vec2 ripple = vec2(0.012, 0.030) * depth * vec2(au_gradientNoise(vec2(p.x * 9.0, depth * 70.0 - 0.7 * uTime)),
                                                     au_gradientNoise(vec2(p.x * 6.0 + 4.0, depth * 55.0 + 0.5 * uTime)));
    vec3 a = au_curtains(vec2(p.x, depth) + ripple) + au_curtains(vec2(p.x, depth) + ripple * vec2(-1.7, 2.3) + vec2(0.0, 0.01));
    return AU_BRIGHTNESS * AU_REFLECTION * 0.5 * a;
}

// The aurora as this camera would record it: as soft as the plate's own edges, and never far brighter than its sky.
vec3 au_recorded(vec2 fragCoord) {
    vec4 plate = stateAt(0);
    float soft = 0.5 * clamp(plate.x, 1.0, 4.0);
    vec3 a = vec3(0.0);
    for (int i = 0; i < 4; i++) a += au_auroraAt(fragCoord + soft * vec2(i < 2 ? 1.0 : -1.0, i % 2 == 0 ? 1.0 : -1.0));
    a *= 0.25;
    float cap = AU_HEADROOM * max(plate.y, 0.02);
    return a / (1.0 + au_luminance(a) / cap);
}

float selection(vec2 uv) {
    vec2 fragCoord = pixel(uv);
    float key = au_skyKey(fragCoord / uSize);
    if (key <= 0.0) return 0.0;
    return key * smoothstep(0.0, 0.012, au_luminance(au_auroraAt(fragCoord)));
}

vec3 material(vec2 uv, vec3 src, float phase) {
    vec2 fragCoord = pixel(uv);
    src = au_srgbToLinear(src);
    vec3 col = src + au_recorded(fragCoord);
    return au_linearToSrgb(col / (1.0 + 0.35 * max(col.g - 0.8, 0.0)));           // keep the brightest green from clipping
}
