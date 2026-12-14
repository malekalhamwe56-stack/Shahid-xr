#include <metal_stdlib>
using namespace metal;

// Puts the processed frame on an output: flat screen, 3D, 360, or inside a virtual room.
// Structs must match Core/Sources/ShahidCore/Uniforms.swift.

struct StageOut {
    float4 position [[position]];
};

struct StageUniforms {
    float2 areaOrigin;   // this eye's part of the drawable
    float2 areaSize;
    float2 destOrigin;   // picture position in drawable pixels
    float2 destSize;
    float2 uvOrigin;     // shown part of the processed frame
    float2 uvSize;
    float disparity;     // 2D-to-3D shift, positive for the left eye
    float convergence;   // depth that stays on the screen plane
    float ambient;       // glow around the picture
    float hdrGain;       // above 1 only on displays with headroom
    uint anaglyph;       // both eyes in one picture, for previews
    float reserved;
};

struct OverlayUniforms {
    float4 rect;         // x, y, width, height in drawable pixels
    float2 drawable;
    float opacity;
    float reserved;
};

struct SphereUniforms {
    float4 basis0;       // camera rotation columns
    float4 basis1;
    float4 basis2;
    float2 areaOrigin;
    float2 areaSize;
    float2 uvOrigin;
    float2 uvSize;
    float tanHalfFov;    // vertical
    float coverage;      // 1 for 360 degrees, 0.5 for 180
    float2 reserved;
};

struct SkyUniforms {
    float4 basis0;
    float4 basis1;
    float4 basis2;
    float4 top;
    float4 horizon;
    float4 ground;
    float4 accent;
    float4 glow;         // average colour of the video, for room lighting
    float2 areaOrigin;
    float2 areaSize;
    float tanHalfFov;
    float time;
    float stars;
    float mountains;
    float waves;
    float grid;
    float city;
    float backdrop;      // 1 when a backdrop image is bound
};

struct MeshVertex {
    float4 position;
    float4 info;         // u, v, kind (0 screen, 1 floor reflection, 2 prop, 3 lamp), shade
};

struct MeshUniforms {
    float4x4 transform;
    float4 glow;
    float2 uvOrigin;
    float2 uvSize;
};

struct MeshOut {
    float4 position [[position]];
    float2 uv;
    float kind;
    float shade;
};

constexpr sampler smooth_sampler(address::clamp_to_edge, filter::linear);
constexpr sampler wrap_sampler(address::repeat, filter::linear);

static float brightness_of(float3 c) {
    return dot(c, float3(0.2126f, 0.7152f, 0.0722f));
}

static float noise_of(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031f);
    p3 += dot(p3, p3.yzx + 33.33f);
    return fract((p3.x + p3.y) * p3.z);
}

static float value_noise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0f - 2.0f * f);
    return mix(mix(noise_of(i), noise_of(i + float2(1, 0)), f.x),
               mix(noise_of(i + float2(0, 1)), noise_of(i + float2(1, 1)), f.x), f.y);
}

vertex StageOut stage_vertex(uint vid [[vertex_id]]) {
    float2 corner = float2(float((vid << 1) & 2), float(vid & 2));
    StageOut out;
    out.position = float4(corner.x * 2.0f - 1.0f, 1.0f - corner.y * 2.0f, 0.0f, 1.0f);
    return out;
}

static float3 eye_sample(texture2d<float> picture, texture2d<float> depth, float2 uv,
                         float disparity, float convergence) {
    if (disparity != 0.0f) {
        float near = depth.sample(smooth_sampler, uv).r;
        uv.x -= disparity * (near - convergence);
    }
    return picture.sample(smooth_sampler, uv).rgb;
}

fragment float4 compose_fragment(StageOut in [[stage_in]],
                                 texture2d<float> picture [[texture(0)]],
                                 texture2d<float> blurred [[texture(1)]],
                                 texture2d<float> depth [[texture(2)]],
                                 constant StageUniforms &u [[buffer(0)]]) {
    float2 p = in.position.xy;
    if (any(p < u.areaOrigin) || any(p >= u.areaOrigin + u.areaSize)) discard_fragment();
    float2 local = p - u.destOrigin;
    if (any(local < 0.0f) || any(local >= u.destSize)) {
        if (u.ambient <= 0.0f) discard_fragment();
        float2 nearest = clamp(local / u.destSize, 0.02f, 0.98f);
        float2 outside = max(max(-local, local - u.destSize), float2(0.0f));
        float fade = exp(-length(outside) / u.areaSize.y * 7.0f);
        float3 glow = blurred.sample(smooth_sampler, u.uvOrigin + nearest * u.uvSize).rgb;
        return float4(glow * u.ambient * fade, 1.0f);
    }
    float2 uv = u.uvOrigin + local / u.destSize * u.uvSize;
    float3 colour = eye_sample(picture, depth, uv, u.disparity, u.convergence);
    if (u.anaglyph != 0u) {
        float3 other = eye_sample(picture, depth, uv, -u.disparity, u.convergence);
        colour = float3(colour.r, other.g, other.b);
    }
    if (u.hdrGain > 1.0f) {
        colour *= 1.0f + (u.hdrGain - 1.0f) * smoothstep(0.7f, 1.0f, brightness_of(colour));
    }
    return float4(colour, 1.0f);
}

struct OverlayOut {
    float4 position [[position]];
    float2 uv;
};

vertex OverlayOut overlay_vertex(uint vid [[vertex_id]], constant OverlayUniforms &u [[buffer(0)]]) {
    float2 corner = float2(float(vid & 1), float((vid >> 1) & 1));
    float2 pixel = u.rect.xy + corner * u.rect.zw;
    OverlayOut out;
    out.position = float4(pixel.x / u.drawable.x * 2.0f - 1.0f, 1.0f - pixel.y / u.drawable.y * 2.0f, 0.0f, 1.0f);
    out.uv = corner;
    return out;
}

fragment float4 overlay_fragment(OverlayOut in [[stage_in]],
                                 texture2d<float> image [[texture(0)]],
                                 constant OverlayUniforms &u [[buffer(0)]]) {
    return image.sample(smooth_sampler, in.uv) * u.opacity;
}

static float3 view_ray(float2 position, float2 origin, float2 size, float tanHalfFov,
                       float3 b0, float3 b1, float3 b2) {
    float2 ndc = (position - origin) / size * 2.0f - 1.0f;
    float3 local = float3(ndc.x * tanHalfFov * size.x / size.y, -ndc.y * tanHalfFov, -1.0f);
    return normalize(b0 * local.x + b1 * local.y + b2 * local.z);
}

fragment float4 sphere_fragment(StageOut in [[stage_in]],
                                texture2d<float> picture [[texture(0)]],
                                constant SphereUniforms &u [[buffer(0)]]) {
    float2 p = in.position.xy;
    if (any(p < u.areaOrigin) || any(p >= u.areaOrigin + u.areaSize)) discard_fragment();
    float3 dir = view_ray(p, u.areaOrigin, u.areaSize, u.tanHalfFov, u.basis0.xyz, u.basis1.xyz, u.basis2.xyz);
    float longitude = atan2(dir.x, -dir.z);
    float latitude = asin(clamp(dir.y, -1.0f, 1.0f));
    float2 at = float2(longitude / (6.2831853f * u.coverage) + 0.5f, 0.5f - latitude / 3.14159265f);
    if (u.coverage < 0.99f && (at.x < 0.0f || at.x > 1.0f)) return float4(0.0f, 0.0f, 0.0f, 1.0f);
    at = float2(fract(at.x), clamp(at.y, 0.0f, 1.0f));
    return float4(picture.sample(smooth_sampler, u.uvOrigin + at * u.uvSize).rgb, 1.0f);
}

fragment float4 sky_fragment(StageOut in [[stage_in]],
                             texture2d<float> backdrop [[texture(0)]],
                             constant SkyUniforms &u [[buffer(0)]]) {
    float2 p = in.position.xy;
    if (any(p < u.areaOrigin) || any(p >= u.areaOrigin + u.areaSize)) discard_fragment();
    float3 dir = view_ray(p, u.areaOrigin, u.areaSize, u.tanHalfFov, u.basis0.xyz, u.basis1.xyz, u.basis2.xyz);
    float azimuth = atan2(dir.x, -dir.z);
    float height = dir.y;
    float3 colour = mix(u.horizon.rgb, u.top.rgb, smoothstep(0.0f, 0.6f, height));

    if (u.stars > 0.0f && height > -0.05f) {
        float2 grid = float2(azimuth * 120.0f, height * 120.0f);
        float2 cell = floor(grid);
        if (noise_of(cell) > 1.0f - 0.03f * u.stars) {
            float2 centre = cell + float2(noise_of(cell + 3.1f), noise_of(cell + 9.7f));
            float twinkle = 0.7f + 0.3f * sin(u.time * 2.0f + noise_of(cell + 1.7f) * 40.0f);
            colour += (1.0f - smoothstep(0.02f, 0.2f, length(grid - centre))) * twinkle;
        }
    }
    if (u.backdrop > 0.5f && fabs(azimuth) < 1.6f && height > -0.25f && height < 0.75f) {
        float2 at = float2(azimuth / 3.2f + 0.5f, 1.0f - (height + 0.25f));
        float edge = smoothstep(1.6f, 1.2f, fabs(azimuth)) * smoothstep(0.75f, 0.55f, height);
        colour = mix(colour, backdrop.sample(smooth_sampler, at).rgb * 0.55f, edge);
    }
    if (u.mountains > 0.0f) {
        float ridge = 0.04f + u.mountains * (0.16f * value_noise(float2(azimuth * 3.0f + 20.0f, 0.5f))
                                             + 0.05f * value_noise(float2(azimuth * 14.0f, 3.5f)));
        if (height < ridge && height > -0.02f) {
            colour = mix(u.ground.rgb, u.horizon.rgb, 0.25f * smoothstep(0.0f, ridge, height));
        }
    }
    if (u.city > 0.0f && height > -0.02f) {
        float column = floor(azimuth * 18.0f);
        float roof = 0.03f + 0.22f * noise_of(float2(column, 4.0f)) * u.city;
        if (height < roof) {
            colour = u.ground.rgb;
            float2 window = float2(azimuth * 160.0f, height * 110.0f);
            if (noise_of(floor(window)) > 0.82f && all(fract(window) > 0.3f)) {
                colour = mix(u.accent.rgb, float3(1.0f, 0.85f, 0.5f), noise_of(floor(window) + 2.0f)) * 0.55f;
            }
        }
    }
    if (height < 0.0f) {
        float depth = 1.6f / max(-height, 0.002f);
        float2 floorPoint = float2(sin(azimuth), -cos(azimuth)) * depth;
        float3 floorColour = u.ground.rgb;
        if (u.waves > 0.0f) {
            float wave = value_noise(floorPoint * 0.35f + float2(u.time * 0.25f, u.time * 0.1f))
                       + 0.5f * value_noise(floorPoint * 1.1f - float2(0.0f, u.time * 0.4f));
            float shine = pow(max(wave - 0.7f, 0.0f), 2.0f) * u.waves;
            floorColour += u.accent.rgb * shine * 2.0f * exp(-depth * 0.03f);
        }
        if (u.grid > 0.0f) {
            float2 line = abs(fract(float2(floorPoint.x, floorPoint.y + u.time * 0.4f) * 0.5f) - 0.5f);
            float strength = (1.0f - smoothstep(0.0f, 0.03f, min(line.x, line.y))) * exp(-depth * 0.04f);
            floorColour += u.accent.rgb * strength * u.grid;
        }
        colour = mix(floorColour, u.horizon.rgb, smoothstep(20.0f, 80.0f, depth));
    }
    // The room picks up the colour of the film.
    colour += u.glow.rgb * u.glow.a * (0.25f + 0.75f * exp(-fabs(height) * 4.0f)) * smoothstep(2.4f, 0.2f, fabs(azimuth));
    return float4(colour, 1.0f);
}

vertex MeshOut mesh_vertex(uint vid [[vertex_id]],
                           const device MeshVertex *vertices [[buffer(0)]],
                           constant MeshUniforms &u [[buffer(1)]]) {
    MeshVertex v = vertices[vid];
    MeshOut out;
    out.position = u.transform * float4(v.position.xyz, 1.0f);
    out.uv = v.info.xy;
    out.kind = v.info.z;
    out.shade = v.info.w;
    return out;
}

fragment float4 mesh_fragment(MeshOut in [[stage_in]],
                              texture2d<float> picture [[texture(0)]],
                              texture2d<float> blurred [[texture(1)]],
                              constant MeshUniforms &u [[buffer(1)]]) {
    if (in.kind < 0.5f) {
        return float4(picture.sample(smooth_sampler, u.uvOrigin + in.uv * u.uvSize).rgb, 1.0f);
    }
    if (in.kind < 1.5f) {
        float3 reflected = blurred.sample(smooth_sampler, u.uvOrigin + clamp(in.uv, 0.0f, 1.0f) * u.uvSize).rgb;
        float fade = in.shade * (0.8f + 0.2f * value_noise(in.uv * 80.0f));
        return float4(reflected * fade, fade);
    }
    if (in.kind < 2.5f) {
        float3 base = float3(0.045f, 0.035f, 0.04f) * in.shade;
        return float4(base + u.glow.rgb * u.glow.a * 0.5f * in.shade, 1.0f);
    }
    return float4(float3(1.0f, 0.7f, 0.35f) * in.shade, 1.0f);
}
