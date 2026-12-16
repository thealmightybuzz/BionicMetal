import Foundation

/// Metal Shading Language source embedded as a string.
///
/// Fallback path: when no compiled `default.metallib` is bundled, the renderer
/// compiles this source at runtime with `MTLDevice.makeLibrary(source:options:)`.
/// `scripts/build_metallib.sh` produces the preferred precompiled library.
///
/// The app uses a solid black background with a high-contrast palette; only the
/// CoreText transcript quad is drawn.
enum MetalShaders {
    static let source = """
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
    """
}
