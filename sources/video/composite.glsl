void main() {
    vec3 src = texelFetch(uPlate, ivec2(gl_FragCoord.xy), 0).rgb;
    float sel = clamp(selection(vUV), 0.0, 1.0);
    if (uView == 3) { outputColor = vec4(vec3(sel > 0.0 ? max(sel, 1.5 / 255.0) : 0.0), 1.0); return; }
    if (uView == 1 || (uView == 2 && vUV.x < uWipe) || sel == 0.0 || uMix == 0.0) {
        outputColor = vec4(src, 1.0); return;
    }
    vec3 processed = clamp(material(vUV, src, uPhase), 0.0, 1.0);
    outputColor = vec4(mix(src, processed, sel * uMix), 1.0);
}
