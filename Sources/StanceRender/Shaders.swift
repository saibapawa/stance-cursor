/// The Metal shaders, compiled when the renderer starts. They are kept as text because
/// `swift build` does not compile `.metal` files into a library the way Xcode does.
let shaderSource = """
#include <metal_stdlib>
using namespace metal;

// Must match `Uniforms` in Rig.swift.
struct Uniforms {
    float4x4 slots[8];   // model meters to view points: x right, y up, z toward the camera
    float4 palette[12];  // rgb, and how much of it glows unshaded
    float4 outline;      // rgb, and the line width in points
    float4 light;        // xyz: the way to the light, in view space
    float4 view;         // xy: half the view's size in points, z: the car's opacity
};

struct VertexIn {
    float4 position [[attribute(0)]];  // w: slot
    float4 normal [[attribute(1)]];    // w: palette entry
    float4 smooth [[attribute(2)]];
};

struct BodyOut {
    float4 position [[position]];
    float4 color [[flat]];
};

static float4 clip(float3 v, float2 extent) {
    return float4(v.xy / extent, 0.5 - v.z / 2048.0, 1);
}

vertex BodyOut body_vertex(VertexIn in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
    float4x4 m = u.slots[int(in.position.w)];
    float3 v = (m * float4(in.position.xyz, 1)).xyz;
    float3 n = normalize((m * float4(in.normal.xyz, 0)).xyz);
    float4 tint = u.palette[int(in.normal.w)];
    float shade = 0.4 + 0.6 * saturate(dot(n, u.light.xyz));
    BodyOut out;
    out.position = clip(v, u.view.xy);
    out.color = float4(tint.rgb * mix(shade, 1.0, tint.a), 1) * u.view.z;
    return out;
}

// The hull: every point pushed outward on screen by the line width, drawn inside out.
vertex BodyOut outline_vertex(VertexIn in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
    float4x4 m = u.slots[int(in.position.w)];
    float3 v = (m * float4(in.position.xyz, 1)).xyz;
    float3 n = normalize((m * float4(in.smooth.xyz, 0)).xyz);
    v.xy += n.xy / max(length(n.xy), 0.3) * u.outline.w;
    BodyOut out;
    out.position = clip(v, u.view.xy);
    out.color = float4(u.outline.rgb, 1) * u.view.z;
    return out;
}

fragment float4 body_fragment(BodyOut in [[stage_in]]) {
    return in.color;
}

// Must match `Sprite` in BeamAndGlow.swift.
struct Sprite {
    float4 frame;  // center, then half size, in view points
    float4 color;  // rgb, and the alpha at the center
    float4 shape;  // x: how much it hides what is under it, 0...1; y: 1 for the pointer's dot
};

struct SpriteOut {
    float4 position [[position]];
    float2 uv;
    float4 color [[flat]];
    float cover [[flat]];
    float dot [[flat]];
};

vertex SpriteOut sprite_vertex(
    uint vertexID [[vertex_id]], uint instance [[instance_id]],
    const device Sprite *sprites [[buffer(0)]], constant float4 &view [[buffer(1)]]
) {
    float2 corner = float2(vertexID & 1, vertexID >> 1) * 2 - 1;
    Sprite s = sprites[instance];
    SpriteOut out;
    out.position = float4((s.frame.xy + corner * s.frame.zw) / view.xy, 0, 1);
    out.uv = corner;
    out.dot = s.shape.y;
    // The dot never fades with the car.
    out.color = float4(s.color.rgb, s.color.a * (s.shape.y > 0.5 ? 1.0 : view.z));
    out.cover = s.shape.x;
    return out;
}

// A soft round blob, premultiplied; or the pointer's dot, a crisp disc with a dark rim.
fragment float4 sprite_fragment(SpriteOut in [[stage_in]]) {
    if (in.dot > 0.5) {
        float r = length(in.uv);
        float pixel = fwidth(r);
        float inside = 1 - smoothstep(1 - pixel, 1, r);
        float rim = smoothstep(in.cover - pixel, in.cover + pixel, r);
        return float4(mix(in.color.rgb, float3(0), rim) * inside, inside);
    }
    float f = saturate(1 - dot(in.uv, in.uv));
    f = f * f * in.color.a;
    return float4(in.color.rgb * f, f * in.cover);
}

// Must match `BeamUniforms` in BeamAndGlow.swift.
struct BeamUniforms {
    float4 from;   // xy: the lamps, z: their radius, w: the spot's radius
    float4 to;     // xy: the target, z: how much the ground is squashed in y, w: brightness
    float4 color;
    float4 view;   // xy: half the view's size in points
};

struct BeamOut {
    float4 position [[position]];
    float2 point;
};

vertex BeamOut beam_vertex(uint vertexID [[vertex_id]], constant BeamUniforms &u [[buffer(0)]]) {
    float2 corner = float2(vertexID & 1, vertexID >> 1) * 2 - 1;
    BeamOut out;
    out.position = float4(corner, 0, 1);
    out.point = corner * u.view.xy;
    return out;
}

// Light on the ground: a cone from the lamps that ends in a round spot, seen from the camera.
fragment float4 beam_fragment(BeamOut in [[stage_in]], constant BeamUniforms &u [[buffer(0)]]) {
    float squash = u.to.z;
    // On the ground, before the camera squashes it, the spot is a circle.
    float2 p = float2(in.point.x, in.point.y / squash);
    float2 a = float2(u.from.x, u.from.y / squash);
    float2 b = float2(u.to.x, u.to.y / squash);
    float ra = u.from.z, rb = u.from.w;

    // The distance to the shape wrapped around both circles.
    float2 ab = b - a;
    float h = length(ab);
    float d = length(p - b) - rb;
    float along = 1;
    if (h > abs(rb - ra) + 0.001) {
        float2 e = ab / h;
        float2 q = p - a;
        float2 w = float2(abs(q.x * e.y - q.y * e.x), dot(q, e));
        float slope = (ra - rb) / h;
        float rise = sqrt(1 - slope * slope);
        float k = dot(w, float2(-slope, rise));
        if (k < 0) {
            d = length(w) - ra;
        } else if (k > rise * h) {
            d = length(w - float2(0, h)) - rb;
        } else {
            d = dot(w, float2(rise, slope)) - ra;
        }
        along = saturate(w.y / h);
    }

    float soft = rb * 0.4;
    float cone = (1 - smoothstep(-soft, soft * 0.5, d)) * mix(0.25, 1.0, along * along);
    float r = length(p - b) / rb;
    float spot = exp(-2.5 * r * r);
    float light = (0.3 * cone + 0.55 * spot) * u.to.w;
    // A deeper ring around the spot, so that white light still shows on a white page.
    float edge = (r - 0.85) / 0.2;
    float ring = 0.3 * exp(-edge * edge) * u.to.w;
    float3 deep = u.color.rgb * float3(0.9, 0.72, 0.4);
    return float4(u.color.rgb * light + deep * ring, light + ring);
}
"""
