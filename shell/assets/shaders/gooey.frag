#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 texelSize;
    float threshold;
    float softness;
    vec4 pillColor;
    vec4 pillColorMid;
    vec4 pillColor2;
    float angleRad;
    float gradEnabled;
    vec4 borderColor;
    float borderWidth;
};

layout(binding = 1) uniform sampler2D source;

float ditherNoise(vec2 uv) {
    vec3 p3 = fract(vec3(uv.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z) - 0.5;
}

void main() {
    // Circular-windowed Gaussian metaball field (~6.0px sigma, 12.5px reach)
    // Produces lush iPhone-like hourglass neck across 0..10px and crisp snap before splitGap (14px)
    float sum = 0.0;
    float totalWeight = 0.0;
    for (int x = -5; x <= 5; ++x) {
        for (int y = -5; y <= 5; ++y) {
            float r2 = float(x * x + y * y);
            if (r2 > 26.0) continue;
            float win = smoothstep(26.0, 15.0, r2);
            float w = exp(-r2 / 11.5) * win;
            vec2 offset = vec2(float(x), float(y)) * texelSize * 2.5;
            sum += texture(source, qt_TexCoord0 + offset).a * w;
            totalWeight += w;
        }
    }
    float alpha = sum / max(0.0001, totalWeight);

    // Screen-space signed distance in pixels from the metaball contour for crisp AA + unified 1px rim
    float grad = max(0.015, length(vec2(dFdx(alpha), dFdy(alpha))));
    float distPx = (alpha - threshold) / grad;
    float aaPx = max(0.55, softness * 10.0);
    float mask = smoothstep(-aaPx, aaPx, distPx);

    vec4 fillCol = pillColor;
    if (gradEnabled > 0.5) {
        vec2 dir = vec2(sin(angleRad), -cos(angleRad));
        vec2 uv = qt_TexCoord0 - vec2(0.5);
        float halfSpan = 0.5 * (abs(dir.x) + abs(dir.y));
        float t = clamp(dot(uv, dir) / max(0.0001, halfSpan) * 0.5 + 0.5, 0.0, 1.0);
        float omt = 1.0 - t;
        fillCol = omt * omt * pillColor + 2.0 * omt * t * pillColorMid + t * t * pillColor2;
        fillCol.rgb = clamp(fillCol.rgb + vec3(ditherNoise(gl_FragCoord.xy) / 255.0), 0.0, 1.0);
    }

    // Unified outer contour rim (flows seamlessly around liquid neck and splits cleanly on snap)
    if (borderWidth > 0.01 && borderColor.a > 0.001) {
        float innerMask = smoothstep(borderWidth - 0.55, borderWidth + 0.55, distPx);
        float rim = clamp(mask - innerMask, 0.0, 1.0) * borderColor.a;
        fillCol.rgb = mix(fillCol.rgb, borderColor.rgb, rim);
        fillCol.a = max(fillCol.a, rim * borderColor.a);
    }

    float outAlpha = mask * qt_Opacity * fillCol.a;
    fragColor = vec4(fillCol.rgb * outAlpha, outAlpha);
}
