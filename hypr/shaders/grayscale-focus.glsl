#version 300 es

// NoxFlow Grayscale Focus shader for Flow State.
// Desaturates the desktop with a gentle contrast lift for distraction-free work.
precision highp float;
in vec2 v_texcoord;
layout(location = 0) out vec4 fragColor;
uniform sampler2D tex;

void main() {
    vec4 pix = texture(tex, v_texcoord);
    float luma = dot(pix.rgb, vec3(0.2126, 0.7152, 0.0722));
    vec3 gray = vec3(luma);
    vec3 graded = mix(vec3(0.5), gray, 1.08);
    fragColor = vec4(clamp(graded, 0.0, 1.0), pix.a);
}
