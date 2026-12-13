#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;
in vec2 vUV;
out vec4 outputColor;
uniform sampler2D uPlate;
uniform sampler2D uState;
uniform vec2 uSize;
uniform float uTime;
uniform int uFrame;
uniform float uPhase;
uniform float uMix;
uniform int uView;
uniform float uWipe;

vec3 plate(vec2 uv) { return texture(uPlate, vec2(uv.x, 1.0 - uv.y)).rgb; }
vec2 pixel(vec2 uv) { return vec2(uv.x, 1.0 - uv.y) * uSize; }
vec4 stateAt(int i) { return texelFetch(uState, ivec2(i, 0), 0); }
