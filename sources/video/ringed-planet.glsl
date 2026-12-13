// ringed-planet.glsl — Banded gas giant with rings drawn over the tracked moon.
// Prompt: "replace the moon with a ringed planet". Phase parameter: position in the clip (0..1), unused here.
// Reads state texel 0 (ringed-planet.state.glsl): the tracked moon, centre.xy and radius in p-space.
// selection(): the planet's disc and its rings around the tracked centre. material(): a banded gas giant lit
// from the side with a tilted ring system; the planet shadows the rings and the rings shadow the planet.
// The moon's own glow in the footage stays and reads as the planet's haze.
// Sources for the retained library routines (Shader Skills, MIT):
// - shader-skills/skills/shader-art-coding/glsl/common.glsl:
//     TAU, rot2
// - shader-skills/skills/shader-art-coding/glsl/hash.glsl:
//     pcgHash, pcg3d, uintToUnit, hash12, hash33
// - shader-skills/skills/shader-art-coding/glsl/noise.glsl:
//     FBM_MAX_OCTAVES, quinticFade, quinticFadeDeriv, latticeGradient, gradientNoiseD, gradientNoise, latticeGradDot, fbm
// - shader-skills/skills/shader-art-coding/glsl/post.glsl:
//     fillAA, strokeAA
// - shader-skills/skills/shader-art-coding/glsl/color.glsl:
//     srgbToLinear, linearToSrgb

// --- common.glsl: TAU, rot2 ---
const float RP_TAU = 6.28318530717959;
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rp_rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
}

// --- hash.glsl: pcgHash, pcg3d, uintToUnit, hash12, hash33 ---
// PCG-style 1D integer hash.
uint rp_pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}
// 3D integer hash, three decorrelated outputs.
uvec3 rp_pcg3d(uvec3 v) {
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
float rp_uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 rp_uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 rp_uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 rp_uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random float in [0,1) for an integer-valued 2D input.
float rp_hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    return rp_uintToUnit(rp_pcgHash(q.x + rp_pcgHash(q.y)));
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 rp_hash33(vec3 p) { return rp_uintToUnit(rp_pcg3d(uvec3(ivec3(floor(p))))); }

// --- noise.glsl: FBM_MAX_OCTAVES, quinticFade, quinticFadeDeriv, latticeGradient, gradientNoiseD, gradientNoise, latticeGradDot, fbm ---
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 rp_quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 rp_quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
// Derivative of quinticFade: 30 t^2 (t - 1)^2.
vec2 rp_quinticFadeDeriv(vec2 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
vec3 rp_quinticFadeDeriv(vec3 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
// Unit gradient for a 2D lattice point.
vec2 rp_latticeGradient(vec2 cell) {
    float a = RP_TAU * rp_hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D gradient (Perlin-style) noise with analytic derivatives. Returns vec3(value, d/dx, d/dy). Gradient noise has less grid-aligned blockiness than value noise. Prefer it for fBm.
vec3 rp_gradientNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = rp_quinticFade(f), du = rp_quinticFadeDeriv(f);
    vec2 ga = rp_latticeGradient(i);
    vec2 gb = rp_latticeGradient(i + vec2(1.0, 0.0));
    vec2 gc = rp_latticeGradient(i + vec2(0.0, 1.0));
    vec2 gd = rp_latticeGradient(i + vec2(1.0, 1.0));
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
float rp_gradientNoise(vec2 p) { return rp_gradientNoiseD(p).x; }
// Dot product of a hashed 3D gradient with the offset to its lattice corner.
float rp_latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = rp_hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}
// 3D gradient noise.
float rp_gradientNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = rp_quinticFade(f);
    return mix(mix(mix(rp_latticeGradDot(i, vec3(0, 0, 0), f), rp_latticeGradDot(i, vec3(1, 0, 0), f), u.x),
                   mix(rp_latticeGradDot(i, vec3(0, 1, 0), f), rp_latticeGradDot(i, vec3(1, 1, 0), f), u.x), u.y),
               mix(mix(rp_latticeGradDot(i, vec3(0, 0, 1), f), rp_latticeGradDot(i, vec3(1, 0, 1), f), u.x),
                   mix(rp_latticeGradDot(i, vec3(0, 1, 1), f), rp_latticeGradDot(i, vec3(1, 1, 1), f), u.x), u.y), u.z);
}
// 3D gradient noise with analytic derivatives. Returns vec4(value, d/dx, d/dy, d/dz); value equals gradientNoise(p). The trilinear blend is expanded as a polynomial in the fade weights, so the gradient is the same blend of the corner gradients plus the chain-rule term of the fade.
vec4 rp_gradientNoiseD(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = rp_quinticFade(f), du = rp_quinticFadeDeriv(f);
    vec3 g000 = rp_hash33(i) * 2.0 - 1.0;
    vec3 g100 = rp_hash33(i + vec3(1, 0, 0)) * 2.0 - 1.0;
    vec3 g010 = rp_hash33(i + vec3(0, 1, 0)) * 2.0 - 1.0;
    vec3 g110 = rp_hash33(i + vec3(1, 1, 0)) * 2.0 - 1.0;
    vec3 g001 = rp_hash33(i + vec3(0, 0, 1)) * 2.0 - 1.0;
    vec3 g101 = rp_hash33(i + vec3(1, 0, 1)) * 2.0 - 1.0;
    vec3 g011 = rp_hash33(i + vec3(0, 1, 1)) * 2.0 - 1.0;
    vec3 g111 = rp_hash33(i + vec3(1, 1, 1)) * 2.0 - 1.0;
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
const int RP_FBM_MAX_OCTAVES = 12;
// Fractional Brownian motion over 2D gradient noise. Each octave is rotated to hide lattice alignment. persistence 0.5 is the classic look (H = 1). Lower is smoother, higher is rougher.
float rp_fbm(vec2 p, int octaves, float lacunarity, float persistence) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < RP_FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * rp_gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / norm;
}
// 2D fBm with the usual defaults (lacunarity 2.01 so octave peaks never re-align, persistence 0.5).
float rp_fbm(vec2 p, int octaves) { return rp_fbm(p, octaves, 2.01, 0.5); }
// fBm over 3D gradient noise.
float rp_fbm(vec3 p, int octaves, float lacunarity, float persistence) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < RP_FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * rp_gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / norm;
}

// --- post.glsl: fillAA, strokeAA ---
// Antialiased fill of a 2D SDF: 1 inside, 0 outside, box-filtered across one pixel. Uses screen derivatives, so call it outside non-uniform branches and loops. For a fixed pixel size use fillAA(d, px).
float rp_fillAA(float d) {
    float w = length(vec2(dFdx(d), dFdy(d)));
    return clamp(0.5 - d / max(w, 1e-6), 0.0, 1.0);
}
// Antialiased fill with an explicit pixel size px (e.g. 2.0 / iResolution.y for the standard uv). Safe in loops and branches.
float rp_fillAA(float d, float px) { return clamp(0.5 - d / px, 0.0, 1.0); }
// Antialiased stroke of half-width hw around the zero line of a 2D SDF.
float rp_strokeAA(float d, float hw, float px) { return rp_fillAA(abs(d) - hw, px); }

// --- color.glsl: srgbToLinear, linearToSrgb ---
/// @use decoding picked colors, palettes used as albedo, and texture samples
vec3 rp_srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
/// @use final output
vec3 rp_linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// --- Ringed planet ---
const float RP_PLANET_SCALE = 6.2;    // planet radius in moon radii
const float RP_RING_INNER = 1.35;     // ring radii in planet radii
const float RP_RING_OUTER = 2.30;
const float RP_RING_TILT = 0.33;      // sine of the ring plane's tilt toward the viewer
const float RP_RING_ROLL = -0.24;     // roll of the whole system on screen, radians
const vec3 RP_LIGHT = normalize(vec3(-0.55, 0.35, 0.76));   // direction to the sun, +z toward the viewer
const float RP_EXPOSURE = 0.90;       // lit side relative to the moon's measured peak
const float RP_GLARE = 4.6;           // radius of the moon's own glare to paint out, in moon radii
const float RP_SKYLIGHT = 0.9;        // skylight on the night side, relative to the measured airlight
const float RP_VEIL = 0.12;           // share of the planet's light the air takes on the way
const vec3 RP_BAND_A = vec3(0.86, 0.80, 0.66);
const vec3 RP_BAND_B = vec3(0.52, 0.60, 0.74);

vec3 rp_tracked() {
    vec4 s = stateAt(0);
    return vec3(s.xy, max(s.z, 1e-3) * RP_PLANET_SCALE);
}

// Position in the planet's frame: centred, rolled, in planet radii.
vec2 rp_planetFrame(vec2 fragCoord, out float px) {
    vec3 t = rp_tracked();
    vec2 p = (2.0 * fragCoord - uSize) / uSize.y;
    px = 2.0 / uSize.y / t.z;
    return rp_rot2(RP_RING_ROLL) * (p - t.xy) / t.z;
}

// Ring opacity at ring-plane radius r (in planet radii): bands, a gap, soft edges.
float rp_ringDensity(float r) {
    float inside = smoothstep(RP_RING_INNER, RP_RING_INNER + 0.06, r) * (1.0 - smoothstep(RP_RING_OUTER - 0.08, RP_RING_OUTER, r));
    float lanes = 0.62 + 0.38 * sin(r * 46.0 + 2.0 * sin(r * 11.0));
    float gap = 1.0 - 0.9 * (1.0 - smoothstep(0.0, 0.035, abs(r - 1.92)));
    return inside * lanes * gap * (0.55 + 0.45 * rp_fbm(vec2(r * 9.0, 1.7), 3));
}

// What the state pass measured on the plate.
vec4 rp_air() { return stateAt(1); }                         // rgb airlight, a grain sigma (display)
float rp_limbPx() { return clamp(stateAt(2).x, 1.0, 3.0); }  // how soft the camera drew the moon's edge
vec3 rp_lightTint() { return stateAt(3).rgb; }

// Light leaving the planet and its rings toward the camera at planet-frame position q, before any air.
// key is the sun as this camera would record it, ambient the skylight on the night side. a = coverage of the pixel.
vec4 rp_radiance(vec2 q, float px, vec3 key, vec3 ambient) {
    float r2 = dot(q, q);
    float disc = 1.0 - smoothstep(1.0 - px, 1.0 + px, sqrt(r2));
    // The ring plane, tilted toward the viewer: screen y is foreshortened by RING_TILT.
    vec2 rp = vec2(q.x, q.y / RP_RING_TILT);
    float rr = length(rp);
    float dens = rp_ringDensity(rr);
    // planet shadow on the rings: a ring point is dark when the sun ray from it passes through the sphere
    vec3 ringPos = vec3(q.x, q.y, -q.y * sqrt(1.0 - RP_RING_TILT * RP_RING_TILT) / RP_RING_TILT);
    float along = dot(ringPos, RP_LIGHT);
    float miss = length(ringPos - along * RP_LIGHT);
    float ringLit = along > 0.0 ? 1.0 : smoothstep(0.92, 1.06, miss);
    vec3 ringCol = mix(vec3(0.78, 0.72, 0.60), vec3(0.60, 0.66, 0.78), 0.5 + 0.5 * sin(rr * 7.0)) * (0.5 * ambient + 0.80 * ringLit * key);
    bool ringInFront = q.y < 0.0;   // the near half of the rings passes in front of the planet
    vec4 acc = vec4(0.0);
    if (!ringInFront) acc = vec4(ringCol, 1.0) * dens * 0.92;
    if (disc > 0.0) {
        vec3 n = vec3(q, sqrt(max(1.0 - r2, 0.0)));
        // bands follow latitude in the planet's own frame, sheared by slow zonal winds
        float lat = n.y * sqrt(1.0 - RP_RING_TILT * RP_RING_TILT) + n.z * RP_RING_TILT;
        float lon = atan(n.x, n.z);
        float wind = 0.05 * uTime * (0.6 + 0.8 * sin(lat * 9.0));
        float band = 0.5 + 0.5 * sin(lat * 21.0 + 2.6 * rp_fbm(vec2(lon * 2.0 + wind, lat * 7.0), 4));
        vec3 albedo = mix(RP_BAND_B, RP_BAND_A, band) * (0.86 + 0.24 * rp_fbm(vec2(lon * 6.0 + wind * 2.0, lat * 30.0), 3));
        float ndl = dot(n, RP_LIGHT);
        float lit = smoothstep(-0.10, 0.55, ndl);
        // ring shadow on the planet: follow the sun ray from the surface to the ring plane
        vec3 planeN = vec3(0.0, sqrt(1.0 - RP_RING_TILT * RP_RING_TILT), RP_RING_TILT);
        float denom = dot(RP_LIGHT, planeN);
        float hit = -dot(n, planeN) / (abs(denom) > 1e-3 ? denom : 1e-3);
        float shadow = hit > 0.0 ? rp_ringDensity(length(n + RP_LIGHT * hit)) : 0.0;
        vec3 planet = albedo * (ambient + 0.95 * lit * (1.0 - 0.75 * shadow) * key);
        planet *= 0.72 + 0.28 * n.z;                                         // limb darkening
        acc = mix(acc, vec4(planet, 1.0), disc);
    }
    if (ringInFront) acc = mix(acc, vec4(ringCol, 1.0), dens * 0.92);
    return acc;
}

float selection(vec2 uv) {
    vec2 fragCoord = pixel(uv);
    float px;
    vec2 q = rp_planetFrame(fragCoord, px);
    float soft = px * rp_limbPx();
    float disc = 1.0 - smoothstep(1.0 - 1.5 * soft, 1.0 + 1.5 * soft, length(q));
    float ring = 0.0;
    for (int i = 0; i < 4; i++) {                                // the rings, grown by the same softness
        vec2 o = soft * vec2(i < 2 ? 1.0 : -1.0, i % 2 == 0 ? 1.0 : -1.0);
        ring = max(ring, step(0.002, rp_ringDensity(length(vec2(q.x + o.x, (q.y + o.y) / RP_RING_TILT)))));
    }
    return max(disc, ring);
}

vec3 material(vec2 uv, vec3 src, float phase) {
    vec2 fragCoord = pixel(uv);
    src = rp_srgbToLinear(src);
    float px;
    vec2 q = rp_planetFrame(fragCoord, px);
    // 1. Sharpness: the planet is drawn through the same lens as the moon. Average it over the measured limb width.
    float soft = px * rp_limbPx();
    // 2. Exposure and colour: the lit side is as bright as this camera saw the moon, in the moon's own colour.
    //    The night side is lit by the sky around it.
    vec4 air = rp_air();
    vec3 key = rp_lightTint() * min(stateAt(2).y, 1.0) * RP_EXPOSURE, ambient = air.rgb * RP_SKYLIGHT;
    vec4 light = vec4(0.0);
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++)
        light += rp_radiance(q + 0.5 * soft * vec2(i, j), px, key, ambient) * (i == 0 && j == 0 ? 4.0 : (i == 0 || j == 0 ? 2.0 : 1.0));
    light /= 16.0;
    // 3. Air: the planet is behind the same haze as the moon. Its light is added to the sky, so the night side
    //    is the colour of the sky, not black. Under the moon's glare the sky is the ring of air measured around it.
    float underDisc = 1.0 - smoothstep(1.0 - 1.5 * soft, 1.0 + 1.5 * soft, length(q));
    // only the moon and its tight glare are painted out; the wide halo is haze in front of the planet and stays
    float moonGlare = 1.0 - smoothstep(RP_GLARE * 0.45, RP_GLARE, length(q) * RP_PLANET_SCALE);
    vec3 sky = mix(src, air.rgb, moonGlare * underDisc);
    vec3 col = sky + light.rgb * (1.0 - RP_VEIL);
    vec3 enc = rp_linearToSrgb(col);
    // 4. Grain: new pixels get the grain measured in the sky beside them, clumped like the plate's.
    vec2 g = fragCoord / 1.7 + float(uFrame) * vec2(37.0, 17.0);
    float grain = rp_gradientNoise(g) * 1.6 + (rp_hash12(fragCoord + float(uFrame) * 13.0) - 0.5) * 1.2;
    enc += air.a * grain * max(light.a, underDisc);
    return enc;
}
