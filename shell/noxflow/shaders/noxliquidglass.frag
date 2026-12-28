#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

// NoxFlow Liquid Glass fragment shader.
// Samples the live backdrop (ScreencopyView via ShaderEffectSource), blurs it
// with a 9-tap kernel, refracts near the rounded glass edge, applies the
// surface tint and adds a top specular rim for the 1px polished edge.
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float itemWidth;
    float itemHeight;
    float cornerRadius;
    float edgeWidth;
    float distortion;
    float blurAmount;
    vec4 tint;
    vec4 rim;
} ubuf;

layout(binding = 1) uniform sampler2D source;

vec3 sampleBackdrop(vec2 uv) {
    vec2 px = 1.0 / vec2(max(ubuf.itemWidth, 1.0), max(ubuf.itemHeight, 1.0));
    vec2 r = px * (1.0 + max(ubuf.blurAmount, 0.0));
    vec3 c = texture(source, uv).rgb * 0.20;
    c += texture(source, uv + vec2(r.x, 0.0)).rgb * 0.12;
    c += texture(source, uv - vec2(r.x, 0.0)).rgb * 0.12;
    c += texture(source, uv + vec2(0.0, r.y)).rgb * 0.12;
    c += texture(source, uv - vec2(0.0, r.y)).rgb * 0.12;
    c += texture(source, uv + r).rgb * 0.08;
    c += texture(source, uv - r).rgb * 0.08;
    c += texture(source, uv + vec2(r.x, -r.y)).rgb * 0.08;
    c += texture(source, uv + vec2(-r.x, r.y)).rgb * 0.08;
    return c;
}

float roundedBoxSDF(vec2 p, vec2 halfSize, float radius) {
    vec2 q = abs(p) - halfSize + vec2(radius);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

void main() {
    vec2 size = vec2(max(ubuf.itemWidth, 1.0), max(ubuf.itemHeight, 1.0));
    vec2 p = qt_TexCoord0 * size;
    vec2 center = size * 0.5;
    float radius = min(ubuf.cornerRadius, min(size.x, size.y) * 0.5);
    float sd = roundedBoxSDF(p - center, center, radius);
    float inside = 1.0 - smoothstep(-1.0, 0.0, sd);

    // Refractive lensing near the rounded border.
    vec2 dir = normalize((p - center) + vec2(0.0001));
    float edge = smoothstep(-ubuf.edgeWidth, 0.0, sd);
    vec2 uv = qt_TexCoord0 + (dir * edge * ubuf.distortion) / size;
    vec2 clampedUv = clamp(uv, vec2(0.001), vec2(0.999));
    vec3 backdrop = sampleBackdrop(clampedUv);

    vec3 rgb = mix(backdrop, ubuf.tint.rgb, ubuf.tint.a);
    // Specular rim: strongest on the top edge, falling off into the body.
    float rimBand = smoothstep(-2.5, -0.5, sd) * (1.0 - smoothstep(-0.5, 0.5, sd));
    float topGlow = 1.0 - smoothstep(0.0, 0.5, qt_TexCoord0.y);
    rgb += ubuf.rim.rgb * ubuf.rim.a * rimBand * (0.35 + topGlow * 1.1);

    float alpha = inside * ubuf.qt_Opacity;
    fragColor = vec4(rgb * alpha, alpha);
}
