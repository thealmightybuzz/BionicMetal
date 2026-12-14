#include <metal_stdlib>
using namespace metal;

struct QuadVSOut {
    float4 position [[position]];
    float2 uv;
};

vertex QuadVSOut quad_vertex(uint vid [[vertex_id]],
                             constant float2 *verts [[buffer(0)]],
                             constant float2 *uvs [[buffer(1)]]) {
    QuadVSOut o;
    o.position = float4(verts[vid], 0.0, 1.0);
    o.uv = uvs[vid];
    return o;
}

fragment float4 textured_fragment(QuadVSOut in [[stage_in]],
                                  texture2d<float> tex [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    return tex.sample(s, in.uv);
}
