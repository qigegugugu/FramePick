import Foundation
import Metal
import QuartzCore
import CoreGraphics

struct PresentUniforms {
    var drawableSize: SIMD2<Float>
    var destOrigin: SIMD2<Float>
    var destSize: SIMD2<Float>
    var clipMode: Float
    var focusMode: Float
}

/// Presents a finished GPU RAW MTLTexture straight into a CAMetalLayer drawable.
/// The drawable is always viewport-sized; the fragment shader samples the source
/// texture only inside the photo's display rectangle (fit/zoom/pan aware). This
/// intentionally avoids getBytes() → CGImage → Core Animation upload.
final class MetalPhotoPresenter: @unchecked Sendable {
    let device: MTLDevice?
    let queue: MTLCommandQueue?
    private let pipeline: MTLRenderPipelineState?

    init() {
        let dev = MTLCreateSystemDefaultDevice()
        device = dev
        queue = dev?.makeCommandQueue()
        var pipe: MTLRenderPipelineState?
        if let dev = dev {
            do {
                let lib = try dev.makeLibrary(source: Self.shaderSource, options: nil)
                if let vf = lib.makeFunction(name: "presentVertex"),
                   let ff = lib.makeFunction(name: "presentFragment") {
                    let desc = MTLRenderPipelineDescriptor()
                    desc.vertexFunction = vf
                    desc.fragmentFunction = ff
                    desc.colorAttachments[0].pixelFormat = .bgra8Unorm
                    pipe = try? dev.makeRenderPipelineState(descriptor: desc)
                }
            } catch {
                FileHandle.standardError.write("MetalPhotoPresenter compile error: \(error)\n".data(using: .utf8)!)
            }
        }
        pipeline = pipe
    }

    var isAvailable: Bool { device != nil && queue != nil && pipeline != nil }

    func present(texture: MTLTexture, dest: CGRect, viewBounds: CGRect, scale: CGFloat, layer: CAMetalLayer, clipMode: Int = 0, focusMode: Int = 0) {
        guard let queue = queue, let pipeline = pipeline, let drawable = layer.nextDrawable() else { return }
        let dw = Float(layer.drawableSize.width), dh = Float(layer.drawableSize.height)
        // AppKit view coords are bottom-left; the drawable/fragment uv is top-left.
        let x0 = Float(dest.minX * scale)
        let y0 = Float((viewBounds.height - dest.maxY) * scale)
        let destW = Float(dest.width * scale), destH = Float(dest.height * scale)
        guard dw > 0, dh > 0, destW > 0, destH > 0 else { return }

        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = drawable.texture
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0.039, green: 0.043, blue: 0.055, alpha: 1.0)
        rpd.colorAttachments[0].storeAction = .store

        guard let cb = queue.makeCommandBuffer(), let enc = cb.makeRenderCommandEncoder(descriptor: rpd) else { return }
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentTexture(texture, index: 0)
        var u = PresentUniforms(drawableSize: SIMD2<Float>(dw, dh),
                                destOrigin: SIMD2<Float>(x0, y0),
                                destSize: SIMD2<Float>(destW, destH),
                                clipMode: Float(clipMode), focusMode: Float(focusMode))
        enc.setFragmentBytes(&u, length: MemoryLayout<PresentUniforms>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cb.present(drawable)
        cb.commit()
    }

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;
    struct PresentUniforms {
        float2 drawableSize;
        float2 destOrigin;
        float2 destSize;
        float clipMode;
        float focusMode;
    };
    struct VOut {
        float4 position [[position]];
        float2 uv;
    };
    vertex VOut presentVertex(uint vid [[vertex_id]]) {
        float2 pos = float2(vid == 1 ? 3.0 : -1.0, vid == 2 ? 3.0 : -1.0);
        VOut o;
        o.position = float4(pos, 0.0, 1.0);
        // NDC (-1,+1) is the top-left of the drawable -> uv (0,0).
        o.uv = float2(pos.x * 0.5 + 0.5, 0.5 - pos.y * 0.5);
        return o;
    }
    fragment float4 presentFragment(VOut in [[stage_in]],
                                    constant PresentUniforms &u [[buffer(0)]],
                                    texture2d<float> tex [[texture(0)]]) {
        constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 p = in.uv * u.drawableSize;
        float2 s = (p - u.destOrigin) / u.destSize;
        if (s.x < 0.0 || s.x > 1.0 || s.y < 0.0 || s.y > 1.0) {
            return float4(0.039, 0.043, 0.055, 1.0);
        }
        float4 c = tex.sample(smp, s);
        if (u.clipMode > 0.5) {
            float hi = max(max(c.r, c.g), c.b);
            bool highlight = hi >= 0.985;
            bool shadow = hi <= 0.025;
            if ((u.clipMode == 1.0 || u.clipMode == 3.0) && highlight) return float4(1.0, 0.18, 0.12, 1.0);
            if ((u.clipMode == 2.0 || u.clipMode == 3.0) && shadow) return float4(0.16, 0.52, 1.0, 1.0);
        }
        if (u.focusMode > 0.5) {
            float2 ts = float2(1.0 / float(tex.get_width()), 1.0 / float(tex.get_height()));
            float3 cl = tex.sample(smp, s - float2(ts.x, 0.0)).rgb;
            float3 cr = tex.sample(smp, s + float2(ts.x, 0.0)).rgb;
            float3 cu = tex.sample(smp, s - float2(0.0, ts.y)).rgb;
            float3 cd = tex.sample(smp, s + float2(0.0, ts.y)).rgb;
            float3 w = float3(0.2126, 0.7152, 0.0722);
            float l = dot(c.rgb, w), ll = dot(cl, w), lr = dot(cr, w), lu = dot(cu, w), ld = dot(cd, w);
            float grad = abs(lr - ll) + abs(ld - lu);
            float detail = abs(4.0 * l - ll - lr - lu - ld);
            bool highEdge = (u.focusMode == 1.0 || u.focusMode == 3.0) && grad > 0.22 && l > 0.06;
            bool fineEdge = (u.focusMode == 2.0 || u.focusMode == 3.0) && detail > 0.12 && grad > 0.04 && l > 0.08;
            if (highEdge) return float4(0.12, 1.0, 0.32, 1.0);
            if (fineEdge) return float4(1.0, 0.22, 0.18, 1.0);
        }
        return float4(c.rgb, 1.0);
    }
    """
}
