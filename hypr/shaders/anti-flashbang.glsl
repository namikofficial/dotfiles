#version 300 es

// NoxFlow Anti-Flashbang shader for Hyprland 0.57 screen_shader.
// Dark-inverts high-luminance surfaces (white docs/terminals) while leaving
// already-dark pixels intact, reducing sudden full-screen white flashes.
precision highp float;
in vec2 v_texcoord;
layout(location = 0) out vec4 fragColor;
uniform sampler2D tex;

void main() {
    vec4 pix = texture(tex, v_texcoord);
    vec3 rgb = pix.rgb;
    float luma = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
    float bright = smoothstep(0.32, 0.72, luma);
    vec3 inverted = (vec3(1.0) - rgb) * 0.84 + vec3(0.015);
    vec3 result = mix(rgb, inverted, bright * 0.92);
    fragColor = vec4(clamp(result, 0.0, 1.0), pix.a);
}
