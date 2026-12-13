#include <metal_stdlib>
using namespace metal;

// Must match VideoUniforms in Core/Sources/ShahidCore/Video.swift (120 bytes).
struct VideoUniforms {
    float2 destOrigin;   // picture position in drawable pixels
    float2 destSize;
    float2 uvOrigin;     // shown part of the source, 0...1
    float2 uvSize;
    float2 redOffset;    // RGB alignment in output pixels, +x right, +y down
    float2 blueOffset;
    float exposure;
    float brightness;
    float contrast;
    float saturation;
    float vibrance;
    float temperature;
    float tint;
    float highlights;
    float shadows;
    float whites;
    float blacks;
    float gammaValue;
    float hue;
    float sharpen;
    float denoise;
    float splitX;
    uint compareMode;    // 0 enhanced, 1 original, 2 split
    uint rotation;       // clockwise quarter turns
};

struct VertexOut {
    float4 position [[position]];
};

// One triangle that covers the whole target.
vertex VertexOut video_vertex(uint vid [[vertex_id]]) {
    float2 corner = float2(float((vid << 1) & 2), float(vid & 2));
    VertexOut out;
    out.position = float4(corner.x * 2.0f - 1.0f, 1.0f - corner.y * 2.0f, 0.0f, 1.0f);
    return out;
}

constexpr sampler linearSampler(address::clamp_to_edge, filter::linear);

static float2 storedUV(float2 uv, uint rotation) {
    if (rotation == 1u) return float2(uv.y, 1.0f - uv.x);
    if (rotation == 2u) return float2(1.0f - uv.x, 1.0f - uv.y);
    if (rotation == 3u) return float2(1.0f - uv.y, uv.x);
    return uv;
}

static float3 fetch(texture2d<float> src, float2 uv, uint rotation) {
    return src.sample(linearSampler, storedUV(uv, rotation)).rgb;
}

static float luma(float3 c) {
    return dot(c, float3(0.2126f, 0.7152f, 0.0722f));
}

static float3 grade(float3 c, constant VideoUniforms &u) {
    if (u.exposure != 0.0f) {
        float3 light = pow(max(c, float3(0.0f)), float3(2.2f)) * exp2(u.exposure);
        c = pow(light, float3(1.0f / 2.2f));
    }
    c *= float3(1.0f + 0.15f * u.temperature, 1.0f - 0.12f * u.tint, 1.0f - 0.15f * u.temperature);

    float blackPoint = -0.1f * u.blacks;
    float whitePoint = 1.0f - 0.1f * u.whites;
    c = (c - blackPoint) / (whitePoint - blackPoint);

    // Shadow and highlight curves leave pure black and pure white where they are.
    float y = clamp(luma(c), 0.0f, 1.0f);
    float shadowWeight = 6.75f * y * (1.0f - y) * (1.0f - y);
    float highlightWeight = 6.75f * y * y * (1.0f - y);
    c += 0.2f * (u.shadows * shadowWeight + u.highlights * highlightWeight);

    c = (c - 0.5f) * (1.0f + u.contrast) + 0.5f;
    c += 0.25f * u.brightness;
    if (u.gammaValue != 1.0f) {
        c = pow(max(c, float3(0.0f)), float3(1.0f / u.gammaValue));
    }

    float spread = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
    float amount = (1.0f + u.saturation) * (1.0f + u.vibrance * (1.0f - clamp(spread, 0.0f, 1.0f)));
    c = mix(float3(luma(c)), c, amount);

    if (u.hue != 0.0f) {
        float angle = u.hue * 3.14159265f;
        float3 axis = float3(0.57735027f);
        c = c * cos(angle) + cross(axis, c) * sin(angle) + axis * dot(axis, c) * (1.0f - cos(angle));
    }
    return clamp(c, 0.0f, 1.0f);
}

// Denoise, then sharpen, on the source pixels around uv.
static float3 detail(texture2d<float> src, float2 uv, constant VideoUniforms &u) {
    float3 centre = fetch(src, uv, u.rotation);
    if (u.denoise <= 0.0f && u.sharpen <= 0.0f) return centre;

    float2 size = float2(float(src.get_width()), float(src.get_height()));
    if (u.rotation == 1u || u.rotation == 3u) size = size.yx;
    float2 texel = 1.0f / size;

    float3 sum = centre;
    float weight = 1.0f;
    float3 cross4 = float3(0.0f);
    float3 low = centre;
    float3 high = centre;
    for (int j = -1; j <= 1; ++j) {
        for (int i = -1; i <= 1; ++i) {
            if (i == 0 && j == 0) continue;
            float3 s = fetch(src, uv + float2(float(i), float(j)) * texel, u.rotation);
            float difference = luma(s) - luma(centre);
            // Bilateral weight: similar neighbours count, edges do not.
            float w = exp(-difference * difference / (2.0f * 0.06f * 0.06f));
            sum += s * w;
            weight += w;
            if (i == 0 || j == 0) {
                cross4 += s;
                low = min(low, s);
                high = max(high, s);
            }
        }
    }
    float3 result = mix(centre, sum / weight, clamp(u.denoise, 0.0f, 1.0f));
    if (u.sharpen > 0.0f) {
        float3 sharpened = result + (result - cross4 * 0.25f) * u.sharpen * 1.5f;
        // Limited to the neighbourhood range, so edges get no halos.
        result = clamp(sharpened, low, high);
    }
    return result;
}

fragment float4 video_fragment(VertexOut in [[stage_in]],
                               texture2d<float> src [[texture(0)]],
                               constant VideoUniforms &u [[buffer(0)]]) {
    float2 local = in.position.xy - u.destOrigin;
    if (local.x < 0.0f || local.y < 0.0f || local.x >= u.destSize.x || local.y >= u.destSize.y) {
        discard_fragment();
    }
    float2 uv = u.uvOrigin + local / u.destSize * u.uvSize;

    bool original = u.compareMode == 1u;
    if (u.compareMode == 2u) {
        if (fabs(in.position.x - u.splitX) < 1.0f) return float4(0.6f, 0.6f, 0.6f, 1.0f);
        original = in.position.x < u.splitX;
    }
    if (original) return float4(fetch(src, uv, u.rotation), 1.0f);

    float3 colour = detail(src, uv, u);
    float2 perPixel = u.uvSize / u.destSize;
    if (any(u.redOffset != float2(0.0f))) {
        colour.r = detail(src, uv - u.redOffset * perPixel, u).r;
    }
    if (any(u.blueOffset != float2(0.0f))) {
        colour.b = detail(src, uv - u.blueOffset * perPixel, u).b;
    }
    return float4(grade(colour, u), 1.0f);
}
