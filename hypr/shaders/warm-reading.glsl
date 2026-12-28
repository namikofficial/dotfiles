#version 300 es

// NoxFlow Warm Reading shader (cinema / evening reading blue-light filter).
precision highp float;
in vec2 v_texcoord;
layout(location = 0) out vec4 fragColor;
uniform sampler2D tex;

void main() {
    vec4 pix = texture(tex, v_texcoord);
    vec3 warm = vec3(
        pix.r * 1.06,
        pix.g * 0.96,
        pix.b * 0.78
    );
    float luma = dot(pix.rgb, vec3(0.2126, 0.7152, 0.0722));
    float warmLuma = dot(warm, vec3(0.2126, 0.7152, 0.0722));
    if (warmLuma > 0.0001) {
        warm *= mix(1.0, luma / warmLuma, 0.35);
    }
    fragColor = vec4(clamp(warm, 0.0, 1.0), pix.a);
}
