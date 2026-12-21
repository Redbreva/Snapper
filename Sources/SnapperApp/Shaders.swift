import Foundation

enum Shaders {
    static let source = #"""
#include <metal_stdlib>
using namespace metal;

struct FSOut {
    float4 position [[position]];
    float2 uv;
};

vertex FSOut fullscreenVertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    FSOut o;
    o.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = float2(p.x, 1.0 - p.y);
    return o;
}

float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float vnoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float a = hash21(i);
    float b = hash21(i + float2(1, 0));
    float c = hash21(i + float2(0, 1));
    float d = hash21(i + float2(1, 1));
    float2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(float2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * vnoise(p);
        p = p * 2.03 + float2(11.7, 6.3);
        a *= 0.5;
    }
    return v;
}

// ---------------------------------------------------------------- 2027 Cyber-Arcade HDR Maze Floor

struct BackdropU {
    float4 params;      // x: time, y: mood (0..3), z: energized (0..1), w: dying (0..1)
    float4 res;         // x: picW (1024), y: picH (768), z: 0, w: 0
    float4 lightPos[8]; // xy: picture coords (y up), z: radius, w: active
    float4 lightCol[8]; // rgb linear HDR light color
};

fragment float4 maze_backdrop_frag(FSOut in [[stage_in]], constant BackdropU& u [[buffer(0)]]) {
    float2 sp = float2(in.uv.x * u.res.x, (1.0 - in.uv.y) * u.res.y);
    float2 uv = sp / u.res.xy;
    float t = u.params.x;
    int mood = int(u.params.y + 0.5) % 4;
    float energized = u.params.z;

    // Deep glossy dark slate floor so glowing neon walls, gold Snapper & jewel pearls POP
    float3 base = float3(0.004, 0.007, 0.018);
    float3 nebA, nebB;
    if (mood == 1) {
        nebA = float3(0.010, 0.022, 0.068);
        nebB = float3(0.045, 0.008, 0.052);
    } else if (mood == 2) {
        nebA = float3(0.008, 0.036, 0.065);
        nebB = float3(0.032, 0.010, 0.058);
    } else if (mood == 3) {
        nebA = float3(0.028, 0.014, 0.062);
        nebB = float3(0.055, 0.012, 0.026);
    } else {
        nebA = float3(0.008, 0.022, 0.065);
        nebB = float3(0.034, 0.010, 0.055);
    }

    float n = fbm(uv * float2(3.2, 2.4) + float2(t * 0.012, -t * 0.009));
    float3 col = base + mix(nebA, nebB, smoothstep(0.28, 0.78, n)) * (0.48 + 0.30 * energized);

    // Subtle recessed architectural floor micro-grid (gives crisp depth & motion feel)
    float2 gUV = sp / 32.0;
    float2 gf = abs(fract(gUV - 0.5) - 0.5) / fwidth(gUV);
    float gridLine = 1.0 - min(min(gf.x, gf.y), 1.0);
    col += float3(0.014, 0.038, 0.095) * gridLine * 0.52;

    // Gentle energized sapphire-emerald ambient pulse (keeps floor deep and crisp)
    if (energized > 0.01) {
        float pulse = 0.5 + 0.5 * sin(t * 6.5);
        col += float3(0.002, 0.008, 0.016) * energized * (0.5 + 0.5 * pulse);
    }

    // 8 balanced dynamic HDR point lights (Snapper, ghosts, fruit, power orbs)
    for (int i = 0; i < 8; i++) {
        float4 lp = u.lightPos[i];
        if (lp.w <= 0.001) continue;
        float dist = length(sp - lp.xy) / max(10.0, lp.z);
        float att = exp(-dist * dist * 2.1) * lp.w;
        col += u.lightCol[i].rgb * att;
    }

    // Subtle edge vignette
    float2 vc = uv - 0.5;
    float vig = 1.0 - dot(vc, vc) * 0.55;
    col *= max(0.35, vig);
    return float4(col, 1.0);
}

// ---------------------------------------------------------------- Sculpted Hi-Res Maze Texture Layer

fragment float4 maze_layer_frag(FSOut in [[stage_in]], texture2d<float> tex [[texture(0)]], sampler samp [[sampler(0)]]) {
    float4 s = tex.sample(samp, in.uv);
    // Modest HDR emissive lift on luminous bevel edges so walls softly glow under bloom
    float lum = dot(s.rgb, float3(0.2126, 0.7152, 0.0722));
    float boost = 1.0 + smoothstep(0.36, 0.95, lum) * 0.55;
    return float4(s.rgb * boost, s.a);
}

// ---------------------------------------------------------------- Authentic BBC MODE 2 Layer

fragment float4 playfield_frag(FSOut in [[stage_in]], texture2d<float> tex [[texture(0)]], sampler samp [[sampler(0)]]) {
    return tex.sample(samp, in.uv);
}

// ---------------------------------------------------------------- Instanced Sprites (World & Overlay)

struct SpriteInst {
    float4 posSize; // center.xy, size.xy
    float4 uv;      // u0, v0, u1, v1
    float4 color;   // premultiplied linear RGBA
    float4 extra;   // x: rotation rad
};

struct SpriteOut {
    float4 pos [[position]];
    float2 uv;
    float4 col;
};

vertex SpriteOut sprite_vert(uint vid [[vertex_id]], uint iid [[instance_id]],
                             const device SpriteInst* inst [[buffer(0)]],
                             constant float4& xform [[buffer(1)]]) {
    const float2 corner[6] = {
        {-0.5, -0.5}, {0.5, -0.5}, {0.5, 0.5},
        {-0.5, -0.5}, {0.5, 0.5}, {-0.5, 0.5}
    };
    const float2 tc[6] = {
        {0, 0}, {1, 0}, {1, 1},
        {0, 0}, {1, 1}, {0, 1}
    };
    SpriteInst s = inst[iid];
    float2 local = corner[vid] * s.posSize.zw;
    float ang = s.extra.x;
    float c = cos(ang), sn = sin(ang);
    float2 rot = float2(local.x * c - local.y * sn, local.x * sn + local.y * c);
    float2 p = s.posSize.xy + rot;
    float2 ndc = (p - xform.xy) * xform.zw * 2.0 - 1.0;

    SpriteOut o;
    o.pos = float4(ndc, 0, 1);
    o.uv = float2(mix(s.uv.x, s.uv.z, tc[vid].x), mix(s.uv.y, s.uv.w, tc[vid].y));
    o.col = s.color;
    return o;
}

fragment float4 sprite_frag(SpriteOut in [[stage_in]], texture2d<float> tex [[texture(0)]], sampler samp [[sampler(0)]]) {
    float4 t = tex.sample(samp, in.uv);
    return t * in.col;
}

// ---------------------------------------------------------------- HDR 4-Level Bloom + ACES Composite

struct CompositeU {
    float4 flash; // rgb flash tint, a intensity
    float4 shake; // xy shake uv offset, z bloom threshold, w bloom intensity
};

fragment float4 bloom_prefilter_frag(FSOut in [[stage_in]], texture2d<float> src [[texture(0)]], sampler samp [[sampler(0)]], constant CompositeU& u [[buffer(0)]]) {
    float3 c = src.sample(samp, in.uv).rgb;
    float l = max(c.r, max(c.g, c.b));
    float thr = max(0.5, u.shake.z);
    float soft = clamp((l - thr + 0.35) / 0.7, 0.0, 1.0);
    float contrib = max(l - thr, soft * soft * 0.28) / max(l, 1e-4);
    return float4(c * contrib, 1.0);
}

fragment float4 bloom_down_frag(FSOut in [[stage_in]], texture2d<float> src [[texture(0)]], sampler samp [[sampler(0)]]) {
    float2 tx = 1.0 / float2(src.get_width(), src.get_height());
    float3 c = src.sample(samp, in.uv + tx * float2(-1, -1)).rgb * 0.25
             + src.sample(samp, in.uv + tx * float2( 1, -1)).rgb * 0.25
             + src.sample(samp, in.uv + tx * float2(-1,  1)).rgb * 0.25
             + src.sample(samp, in.uv + tx * float2( 1,  1)).rgb * 0.25;
    return float4(c, 1.0);
}

fragment float4 bloom_up_frag(FSOut in [[stage_in]], texture2d<float> base [[texture(0)]], texture2d<float> blur [[texture(1)]], sampler samp [[sampler(0)]]) {
    float2 tx = 1.0 / float2(blur.get_width(), blur.get_height());
    float3 b = blur.sample(samp, in.uv).rgb * 0.25
             + blur.sample(samp, in.uv + tx * float2(-1.2, 0)).rgb * 0.125
             + blur.sample(samp, in.uv + tx * float2( 1.2, 0)).rgb * 0.125
             + blur.sample(samp, in.uv + tx * float2(0, -1.2)).rgb * 0.125
             + blur.sample(samp, in.uv + tx * float2(0,  1.2)).rgb * 0.125
             + blur.sample(samp, in.uv + tx * float2(-1, -1)).rgb * 0.0625
             + blur.sample(samp, in.uv + tx * float2( 1, -1)).rgb * 0.0625
             + blur.sample(samp, in.uv + tx * float2(-1,  1)).rgb * 0.0625
             + blur.sample(samp, in.uv + tx * float2( 1,  1)).rgb * 0.0625;
    return float4(base.sample(samp, in.uv).rgb + b * 0.72, 1.0);
}

float3 aces_tonemap(float3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

fragment float4 composite_frag(FSOut in [[stage_in]],
                               texture2d<float> scene [[texture(0)]],
                               texture2d<float> bloom [[texture(1)]],
                               sampler samp [[sampler(0)]],
                               constant CompositeU& u [[buffer(0)]]) {
    float2 uv = clamp(in.uv + u.shake.xy, 0.0, 1.0);
    float3 hdr = scene.sample(samp, uv).rgb;
    float3 b = bloom.sample(samp, uv).rgb * u.shake.w;
    float3 col = hdr + b;
    col = mix(col, col + u.flash.rgb * u.flash.a, step(0.001, u.flash.a));
    return float4(aces_tonemap(col), 1.0);
}
"""#
}
