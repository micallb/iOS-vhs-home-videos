#include <metal_stdlib>
using namespace metal;

// One chain for every format: the camera frame is cropped to 4:3 and the date stamp
// is burned in (source pass), then the tape pass gives it the format's picture.

struct VOut {
    float4 pos [[position]];
    float2 uv;
};

vertex VOut fullscreen_vertex(uint vid [[vertex_id]]) {
    float2 p = float2(float((vid << 1) & 2), float(vid & 2));
    VOut o;
    o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = float2(p.x, 1.0 - p.y);
    return o;
}

// Keep in step with SourceUniforms in LookRenderer.swift (all floats, same order).
struct SourceUniforms {
    float cropX; float cropY; float cropW; float cropH;
    float stampX; float stampY; float stampW; float stampH;
    float stampOn; float outW; float outH; float pad;
};

// Keep in step with TapeUniforms in LookRenderer.swift (all floats, same order).
struct TapeUniforms {
    float width; float height; float time; float frame;
    float lumaBlur; float chromaBlur; float chromaShift; float chromaLag;
    float sharpen; float noise; float chromaNoise; float saturation;
    float warmth; float blackLift; float highlightClip; float headSwitch;
    float wobble; float dropout; float interlace; float blockSoft;
    float crunch; float skew; float vignette; float gamma;
    float bloom; float hasPrev; float fade; float night;
};

static float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

static float hash12(float2 p) {
    float3 p3 = fract(float3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

static float3 rgb2yiq(float3 c) {
    return float3(dot(c, float3(0.299, 0.587, 0.114)),
                  dot(c, float3(0.596, -0.274, -0.322)),
                  dot(c, float3(0.211, -0.523, 0.312)));
}

static float3 yiq2rgb(float3 y) {
    return float3(y.x + 0.956 * y.y + 0.621 * y.z,
                  y.x - 0.272 * y.y - 0.647 * y.z,
                  y.x - 1.106 * y.y + 1.703 * y.z);
}

fragment float4 source_fragment(VOut in [[stage_in]],
                                texture2d<float> cam [[texture(0)]],
                                texture2d<float> stamp [[texture(1)]],
                                constant SourceUniforms& u [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 crop = float2(u.cropW, u.cropH);
    float2 suv = float2(u.cropX, u.cropY) + in.uv * crop;
    // 4 taps per output pixel so the downscale from the sensor doesn't shimmer.
    float2 q = crop / max(float2(u.outW, u.outH), float2(1.0)) * 0.25;
    float3 c = (cam.sample(s, suv + float2(-q.x, -q.y)).rgb +
                cam.sample(s, suv + float2( q.x, -q.y)).rgb +
                cam.sample(s, suv + float2(-q.x,  q.y)).rgb +
                cam.sample(s, suv + float2( q.x,  q.y)).rgb) * 0.25;
    if (u.stampOn > 0.5 && u.stampW > 0.0 && u.stampH > 0.0) {
        float2 t = (in.uv - float2(u.stampX, u.stampY)) / float2(u.stampW, u.stampH);
        if (t.x >= 0.0 && t.y >= 0.0 && t.x <= 1.0 && t.y <= 1.0) {
            constexpr sampler n(filter::nearest, address::clamp_to_edge);
            float4 st = stamp.sample(n, t);
            c = mix(c, st.rgb, st.a);
        }
    }
    return float4(c, 1.0);
}

fragment float4 tape_fragment(VOut in [[stage_in]],
                              texture2d<float> src [[texture(0)]],
                              texture2d<float> prev [[texture(1)]],
                              constant TapeUniforms& u [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 size = float2(max(u.width, 1.0), max(u.height, 1.0));
    float2 px = in.uv * size;
    float line = floor(px.y);
    float t = u.time;
    float fr = u.frame;

    // Tracking wobble (slow sway plus line jitter) and rolling-shutter skew.
    float dx = u.wobble * (sin(line * 0.021 + t * 1.7) * 0.6
                           + sin(line * 0.13 + t * 7.3) * 0.25
                           + (hash11(line + fr * 17.0) - 0.5) * 0.5);
    dx += u.skew * (in.uv.y - 0.5);

    // Head switching: the last lines of the frame tear sideways and lose colour.
    float hs = 0.0;
    if (u.headSwitch > 0.0 && in.uv.y > 1.0 - u.headSwitch) {
        hs = clamp((in.uv.y - (1.0 - u.headSwitch)) / u.headSwitch, 0.0, 1.0);
        dx += (6.0 + 16.0 * hash11(line * 3.1 + fr)) * (0.35 + hs);
    }
    float2 base = float2(px.x + dx, px.y);

    // Luma: horizontal low-pass (tape bandwidth).
    float Y = 0.0; float wsum = 0.0;
    float Yw = 0.0; float wsum2 = 0.0;
    float spreadW = max(u.lumaBlur, 1.0) * 1.6;
    for (int i = -3; i <= 3; i++) {
        float fi = float(i);
        float w = exp(-fi * fi / 4.5);
        Y += rgb2yiq(src.sample(s, (base + float2(fi * u.lumaBlur * 0.5, 0.0)) / size).rgb).x * w;
        Yw += rgb2yiq(src.sample(s, (base + float2(fi * spreadW, 0.0)) / size).rgb).x * w;
        wsum += w;
    }
    Y /= wsum;
    Yw /= wsum;
    wsum2 = 0.0;

    // Edge enhancement: camcorders and pocket cams sharpened, which rings on edges.
    Y += (Y - Yw) * u.sharpen;

    // Chroma: much lower bandwidth than luma, and it trails to the right.
    float2 IQ = float2(0.0);
    for (int j = -4; j <= 4; j++) {
        float fj = float(j);
        float w = exp(-fj * fj / 8.0);
        float2 p = base + float2(fj * u.chromaBlur * 0.5 - u.chromaShift, 0.0);
        IQ += rgb2yiq(src.sample(s, p / size).rgb).yz * w;
        wsum2 += w;
    }
    IQ /= wsum2;

    // Block structure: DV's 8x8 softness, and the pocket cam's crunchy macroblocks.
    if (u.blockSoft > 0.0 || u.crunch > 0.0) {
        float2 b8 = (floor(base / 8.0) * 8.0 + 4.0) / size;
        float Yb = rgb2yiq(src.sample(s, b8).rgb).x;
        Y = mix(Y, Yb, u.blockSoft + u.crunch * 0.3);
        if (u.crunch > 0.0) {
            float2 b16 = (floor(base / 16.0) * 16.0 + 8.0) / size;
            IQ = mix(IQ, rgb2yiq(src.sample(s, b16).rgb).yz, u.crunch * 0.6);
            float levels = mix(256.0, 28.0, u.crunch);
            Y = floor(Y * levels + 0.5) / levels;
            // mosquito noise around edges
            Y += (hash12(floor(px / 2.0) + fr) - 0.5) * abs(Y - Yw) * u.crunch * 0.8;
        }
    }

    // Temporal: chroma lag (colour smears behind motion) and interlace combing.
    if (u.hasPrev > 0.5) {
        float3 p = rgb2yiq(prev.sample(s, in.uv).rgb);
        IQ = mix(IQ, p.yz, u.chromaLag);
        if (u.interlace > 0.0 && fmod(line, 2.0) > 0.5) {
            Y = mix(Y, p.x, u.interlace);
        }
    }

    // Noise: grain, line noise and coloured snow.
    Y += (hash12(px + float2(fr * 13.0, fr * 7.0)) - 0.5) * u.noise;
    Y += (hash11(line + fr * 91.0) - 0.5) * u.noise * 0.4;
    float2 cn = float2(hash12(float2(floor(px.x / 3.0), line) + fr * 3.7),
                       hash12(float2(floor(px.x / 3.0) + 71.0, line) + fr * 5.3)) - 0.5;
    IQ += cn * u.chromaNoise;

    // Dropouts: short white streaks where the oxide is missing.
    float r = hash11(line * 7.7 + fr * 131.0);
    if (r < u.dropout) {
        float sx = hash11(line + fr * 3.0) * size.x;
        float len = 16.0 + 120.0 * hash11(line * 1.3 + fr);
        if (px.x >= sx && px.x <= sx + len) {
            float k = 1.0 - (px.x - sx) / len;
            Y = mix(Y, 0.95, 0.85 * k);
            IQ *= 0.2;
        }
    }

    if (hs > 0.0) {
        Y += (hash12(px + fr) - 0.5) * 0.25 * hs;
        IQ *= 1.0 - 0.85 * hs;
    }

    float3 c = yiq2rgb(float3(Y, IQ * u.saturation));

    // Night mode: the sensor gained right up, everything rendered in phosphor green.
    if (u.night > 0.5) {
        float n = clamp(Y * 1.9 + 0.04, 0.0, 1.0);
        n += (hash12(px * 1.7 + fr * 3.0) - 0.5) * 0.16;
        c = float3(0.30, 1.0, 0.36) * n + float3(0.0, 0.03, 0.0);
    }

    // Grade: warm or cool whites, blown highlights, lifted blacks, bloom, vignette.
    c *= float3(1.0 + u.warmth * 0.07, 1.0 + u.warmth * 0.015, 1.0 - u.warmth * 0.09);
    c = pow(max(c, float3(0.0)), float3(max(u.gamma, 0.2)));
    float lum = dot(c, float3(0.299, 0.587, 0.114));
    c += max(Yw - 0.72, 0.0) * u.bloom;
    c = c * (1.0 + u.highlightClip * 0.45);
    c = mix(c, float3(1.0), smoothstep(0.78, 1.0, lum) * u.highlightClip * 0.55);
    c = c * (1.0 - u.blackLift) + u.blackLift;
    float d = distance(in.uv, float2(0.5));
    c *= 1.0 - (u.vignette + u.night * 0.35) * smoothstep(0.35, 0.85, d);
    c *= 1.0 - clamp(u.fade, 0.0, 1.0);
    return float4(clamp(c, 0.0, 1.0), 1.0);
}

fragment float4 display_fragment(VOut in [[stage_in]], texture2d<float> img [[texture(0)]],
                                 constant float4 &d [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float3 c = img.sample(s, in.uv).rgb;
    if (d.x > 0.5) {
        // A tiny monochrome viewfinder tube: slightly blue-white, soft scan lines.
        float y = dot(c, float3(0.299, 0.587, 0.114));
        y = pow(clamp(y * 1.08, 0.0, 1.0), 0.9);
        float h = max(float(img.get_height()), 1.0);
        y *= 0.88 + 0.12 * sin(in.uv.y * h * 3.14159);
        c = float3(y * 0.93, y * 0.97, y);
    }
    return float4(c, 1.0);
}

// MARK: - The CRT television

// Keep in step with CRTUniforms in CRTRenderer.swift (all floats, same order).
struct CRTUniforms {
    float width; float height; float time; float power;
    float search; float hasFrame; float pad1; float pad2;
};

static float roundBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

fragment float4 crt_fragment(VOut in [[stage_in]],
                             texture2d<float> img [[texture(0)]],
                             constant CRTUniforms& u [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 c = in.uv - 0.5;
    // the curved face of the tube
    float r2 = dot(c, c);
    float2 cu = c * (1.0 + 0.10 * r2 + 0.05 * r2 * r2);

    // power: the picture opens from a bright line (and closes back to a dot)
    float p = clamp(u.power, 0.0, 1.0);
    float sy = max(smoothstep(0.18, 0.85, p), 0.004);
    float sx = max(smoothstep(0.0, 0.22, p), 0.004);
    float2 uv = cu / float2(sx, sy) + 0.5;
    float boost = 1.0 + (1.0 - smoothstep(0.35, 1.0, p)) * 3.0;

    float3 col = float3(0.0);
    bool inside = uv.x >= 0.0 && uv.x <= 1.0 && uv.y >= 0.0 && uv.y <= 1.0;
    if (inside && p > 0.001) {
        float t = u.time;
        float2 suv = uv;
        // searching: the picture jitters and noise bars roll through it
        float bar = 0.0;
        if (u.search > 0.0) {
            suv.x += (fract(sin(floor(uv.y * 240.0) * 12.9898 + t * 60.0) * 43758.5453) - 0.5) * 0.006 * u.search;
            for (int k = 0; k < 2; k++) {
                float cy = fract(t * 0.45 + float(k) * 0.5);
                float d = abs(uv.y - cy);
                bar = max(bar, 1.0 - smoothstep(0.0, 0.05, d));
            }
            bar *= u.search;
        }
        if (u.hasFrame > 0.5) {
            float2 px = 1.0 / max(float2(u.width, u.height), float2(1.0));
            float3 base = img.sample(s, suv).rgb;
            float3 glow = (img.sample(s, suv + float2(px.x * 3.0, 0.0)).rgb +
                           img.sample(s, suv - float2(px.x * 3.0, 0.0)).rgb +
                           img.sample(s, suv + float2(0.0, px.y * 3.0)).rgb +
                           img.sample(s, suv - float2(0.0, px.y * 3.0)).rgb) * 0.25;
            col = base + glow * 0.22;
        } else {
            // the deck's blue screen
            col = float3(0.06, 0.12, 0.78);
        }
        if (bar > 0.0) {
            float n = fract(sin(dot(floor(uv * float2(320.0, 240.0)) + t * 37.0, float2(12.9898, 78.233))) * 43758.5453);
            col = mix(col, float3(n), bar * 0.85);
        }
        // scanlines and the aperture grille
        float scan = 0.70 + 0.30 * pow(sin(uv.y * 240.0 * 3.14159), 2.0);
        col *= scan;
        float m = fmod(floor(in.pos.x), 3.0);
        float3 mask = float3(m < 0.5 ? 1.0 : 0.82, (m > 0.5 && m < 1.5) ? 1.0 : 0.82, m > 1.5 ? 1.0 : 0.82);
        col *= mask * 1.12;
        col *= boost;
    }
    // the tube's rounded edge and darker corners
    float edge = roundBox(cu, float2(0.5, 0.5), 0.08);
    col *= 1.0 - smoothstep(-0.03, 0.0, edge);
    col *= 1.0 - 0.45 * smoothstep(0.12, 0.5, r2 * 2.0);
    // the glass is never quite black
    col += float3(0.025, 0.028, 0.03) * (1.0 - smoothstep(-0.01, 0.0, edge));
    return float4(clamp(col, 0.0, 1.0), 1.0);
}
