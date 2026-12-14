#include <metal_stdlib>
using namespace metal;

// The picture pass: one decoded frame in, one processed, upright frame out.
// Must match PictureUniforms in Core/Sources/ShahidCore/Uniforms.swift (192 bytes).
struct PictureUniforms {
    float4 faces[4];     // face boxes as x, y, width, height in 0...1
    float2 outSize;      // size of the processed frame in pixels
    float2 redOffset;    // RGB alignment in processed pixels, +x right, +y down
    float2 blueOffset;
    float sharpen;
    float textureBoost;
    float denoise;
    float chromaDenoise;
    float deblock;
    float deband;
    float scratch;
    float localContrast;
    float localShadows;
    float highlightProtection;
    float faceDetail;
    float grain;
    float grainSize;
    float vignette;
    float distortion;
    float redScale;
    float blueScale;
    float seed;
    float lutSize;
    float reserved;
    uint compareMode;    // 0 enhanced, 1 original, 2 split
    uint rotation;       // clockwise quarter turns
    uint faceCount;
    uint useLUT;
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

static float hash21(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031f);
    p3 += dot(p3, p3.yzx + 33.33f);
    return fract((p3.x + p3.y) * p3.z);
}

static float2 orientedSize(texture2d<float> src, uint rotation) {
    float2 size = float2(float(src.get_width()), float(src.get_height()));
    if (rotation == 1u || rotation == 3u) return size.yx;
    return size;
}

// Cleans and sharpens the source around uv. `extra` adds gentle sharpening inside faces.
static float3 detail(texture2d<float> src, float2 uv, constant PictureUniforms &u, float extra) {
    float3 centre = fetch(src, uv, u.rotation);
    float2 size = orientedSize(src, u.rotation);
    float2 texel = 1.0f / size;

    // Film scratches: a thin line that differs from both sides.
    if (u.scratch > 0.0f) {
        float3 left = fetch(src, uv - float2(2.0f * texel.x, 0.0f), u.rotation);
        float3 right = fetch(src, uv + float2(2.0f * texel.x, 0.0f), u.rotation);
        float a = luma(centre) - luma(left);
        float b = luma(centre) - luma(right);
        if (a * b > 0.0f && min(fabs(a), fabs(b)) > mix(0.25f, 0.06f, u.scratch) &&
            fabs(luma(left) - luma(right)) < 0.12f) {
            centre = (left + right) * 0.5f;
        }
    }

    // Blocking: soften small steps on the 8 x 8 grid that video codecs use.
    if (u.deblock > 0.0f) {
        float2 pixel = uv * size;
        float2 inBlock = fmod(pixel, 8.0f);
        if (inBlock.x < 1.0f || inBlock.x > 7.0f) {
            float3 other = fetch(src, uv + float2((inBlock.x < 1.0f ? -1.5f : 1.5f) * texel.x, 0.0f), u.rotation);
            if (fabs(luma(other) - luma(centre)) < 0.08f) centre = mix(centre, (centre + other) * 0.5f, u.deblock);
        }
        if (inBlock.y < 1.0f || inBlock.y > 7.0f) {
            float3 other = fetch(src, uv + float2(0.0f, (inBlock.y < 1.0f ? -1.5f : 1.5f) * texel.y), u.rotation);
            if (fabs(luma(other) - luma(centre)) < 0.08f) centre = mix(centre, (centre + other) * 0.5f, u.deblock);
        }
    }

    // Banding: in flat areas, blend with distant samples in a random direction.
    if (u.deband > 0.0f) {
        float angle = hash21(uv * size + u.seed) * 6.2831853f;
        float radius = 6.0f + 10.0f * hash21(uv * size + 7.3f);
        float2 a = float2(cos(angle), sin(angle)) * radius * texel;
        float2 b = float2(-a.y, a.x) * size.yx * texel;
        b = float2(-sin(angle), cos(angle)) * radius * texel;
        float3 s0 = fetch(src, uv + a, u.rotation);
        float3 s1 = fetch(src, uv - a, u.rotation);
        float3 s2 = fetch(src, uv + b, u.rotation);
        float3 s3 = fetch(src, uv - b, u.rotation);
        float limit = 0.012f + 0.03f * u.deband;
        float3 spread = max(max(abs(s0 - centre), abs(s1 - centre)), max(abs(s2 - centre), abs(s3 - centre)));
        if (max(spread.r, max(spread.g, spread.b)) < limit) centre = (s0 + s1 + s2 + s3 + centre) * 0.2f;
    }

    if (u.denoise <= 0.0f && u.sharpen <= 0.0f && u.chromaDenoise <= 0.0f && u.textureBoost <= 0.0f && extra <= 0.0f) {
        return centre;
    }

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

    // Colour noise: keep brightness, average colour over a wider ring.
    if (u.chromaDenoise > 0.0f) {
        float3 ring = float3(0.0f);
        ring += fetch(src, uv + float2(3.0f, 0.0f) * texel, u.rotation);
        ring += fetch(src, uv - float2(3.0f, 0.0f) * texel, u.rotation);
        ring += fetch(src, uv + float2(0.0f, 3.0f) * texel, u.rotation);
        ring += fetch(src, uv - float2(0.0f, 3.0f) * texel, u.rotation);
        ring = (ring + result) * 0.2f;
        float y = luma(result);
        float3 chroma = mix(result - y, ring - luma(ring), u.chromaDenoise);
        result = y + chroma;
    }

    float amount = u.sharpen * 1.5f + extra;
    if (amount > 0.0f) {
        float3 sharpened = result + (result - cross4 * 0.25f) * amount;
        // Limited to the neighbourhood range, so edges get no halos.
        result = clamp(sharpened, low, high);
    }
    if (u.textureBoost > 0.0f) {
        // Amplifies fine, low-contrast detail and leaves strong edges alone.
        float3 fine = centre - cross4 * 0.25f;
        float gate = 1.0f - smoothstep(0.02f, 0.12f, fabs(luma(fine)));
        result += fine * u.textureBoost * 1.2f * gate;
    }
    return result;
}

static float faceWeight(float2 uv, constant PictureUniforms &u) {
    float weight = 0.0f;
    for (uint i = 0; i < min(u.faceCount, 4u); ++i) {
        float4 box = u.faces[i];
        float2 d = (uv - (box.xy + box.zw * 0.5f)) / max(box.zw * 0.6f, float2(0.001f));
        weight = max(weight, 1.0f - smoothstep(0.6f, 1.0f, length(d)));
    }
    return weight;
}

fragment float4 picture_fragment(VertexOut in [[stage_in]],
                                 texture2d<float> src [[texture(0)]],
                                 texture2d<float> blurred [[texture(1)]],
                                 texture3d<float> lut [[texture(2)]],
                                 constant PictureUniforms &u [[buffer(0)]]) {
    float2 uv = in.position.xy / u.outSize;
    float2 d = uv - 0.5f;

    bool original = u.compareMode == 1u;
    if (u.compareMode == 2u) {
        if (fabs(in.position.x - u.outSize.x * 0.5f) < 1.0f) return float4(0.6f, 0.6f, 0.6f, 1.0f);
        original = uv.x < 0.5f;
    }
    if (original) return float4(fetch(src, uv, u.rotation), 1.0f);

    float bend = 1.0f + u.distortion * 0.3f * dot(d, d);
    float2 centreUV = 0.5f + d * bend;
    if (centreUV.x < 0.0f || centreUV.x > 1.0f || centreUV.y < 0.0f || centreUV.y > 1.0f) {
        return float4(0.0f, 0.0f, 0.0f, 1.0f);
    }

    float face = u.faceDetail > 0.0f ? faceWeight(centreUV, u) : 0.0f;
    float extra = face * u.faceDetail * 0.8f;
    float3 colour = detail(src, centreUV, u, extra);

    float2 perPixel = 1.0f / u.outSize;
    if (u.redScale != 0.0f || any(u.redOffset != float2(0.0f))) {
        float2 at = 0.5f + d * bend * (1.0f - u.redScale * 0.01f) - u.redOffset * perPixel;
        colour.r = detail(src, at, u, extra).r;
    }
    if (u.blueScale != 0.0f || any(u.blueOffset != float2(0.0f))) {
        float2 at = 0.5f + d * bend * (1.0f - u.blueScale * 0.01f) - u.blueOffset * perPixel;
        colour.b = detail(src, at, u, extra).b;
    }

    if (u.localContrast > 0.0f || u.localShadows > 0.0f) {
        float3 area = blurred.sample(linearSampler, centreUV).rgb;
        float y = luma(colour);
        float around = luma(area);
        float protect = 1.0f - u.highlightProtection * smoothstep(0.65f, 1.0f, y);
        colour += clamp(y - around, -0.2f, 0.2f) * u.localContrast * 0.9f * protect;
        colour += u.localShadows * 0.22f * (1.0f - smoothstep(0.0f, 0.45f, around)) * (1.0f - y) * smoothstep(0.0f, 0.06f, y);
    }
    colour = clamp(colour, 0.0f, 1.0f);

    if (u.useLUT != 0u) {
        float n = u.lutSize;
        colour = lut.sample(linearSampler, colour * ((n - 1.0f) / n) + 0.5f / n).rgb;
    }

    if (u.grain > 0.0f) {
        float cell = 1.0f + u.grainSize * 3.0f;
        float noise = hash21(floor(in.position.xy / cell) + u.seed * 91.7f) - 0.5f;
        float response = 1.0f - fabs(luma(colour) - 0.45f) * 1.3f;
        colour += noise * u.grain * 0.16f * max(response, 0.2f);
    }
    if (u.vignette > 0.0f) {
        colour *= 1.0f - u.vignette * smoothstep(0.3f, 0.75f, length(d));
    }
    return float4(clamp(colour, 0.0f, 1.0f), 1.0f);
}

// A small, smooth copy of the frame: the neighbourhood brightness for local contrast and the ambient glow.
fragment float4 blur_fragment(VertexOut in [[stage_in]],
                              texture2d<float> src [[texture(0)]],
                              constant PictureUniforms &u [[buffer(0)]]) {
    float2 uv = in.position.xy / u.outSize;
    float2 step = 1.0f / u.outSize / 4.0f;
    float3 sum = float3(0.0f);
    for (int j = -2; j < 2; ++j) {
        for (int i = -2; i < 2; ++i) {
            sum += fetch(src, uv + (float2(float(i), float(j)) + 0.5f) * step, u.rotation);
        }
    }
    return float4(sum / 16.0f, 1.0f);
}
