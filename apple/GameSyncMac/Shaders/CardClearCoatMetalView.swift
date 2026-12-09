import AppKit
import Metal
import QuartzCore
import SwiftUI

/// Compiles GameSync's clear-coat specular sweep + rim-light Metal shader at runtime
/// using macOS's built-in Metal compiler (no separate Xcode MetalToolchain required).
/// Renders on demand only while a card is hovered or resized, so idle GPU cost is zero.
@MainActor
private final class CardClearCoatPipeline {
    static let shared = CardClearCoatPipeline()

    let device: (any MTLDevice)?
    let commandQueue: (any MTLCommandQueue)?
    let pipelineState: (any MTLRenderPipelineState)?

    private init() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let commandQueue = device.makeCommandQueue() else {
            self.device = nil
            self.commandQueue = nil
            self.pipelineState = nil
            return
        }

        self.device = device
        self.commandQueue = commandQueue

        do {
            let library = try device.makeLibrary(source: Self.shaderSource, options: nil)
            guard let vertexFn = library.makeFunction(name: "clear_coat_vertex"),
                  let fragmentFn = library.makeFunction(name: "clear_coat_fragment") else {
                self.pipelineState = nil
                return
            }

            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertexFn
            descriptor.fragmentFunction = fragmentFn
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            descriptor.colorAttachments[0].isBlendingEnabled = true
            descriptor.colorAttachments[0].rgbBlendOperation = .add
            descriptor.colorAttachments[0].alphaBlendOperation = .add
            descriptor.colorAttachments[0].sourceRGBBlendFactor = .one
            descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            descriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
            descriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha

            self.pipelineState = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            self.pipelineState = nil
        }
    }

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct ClearCoatUniforms {
        float2 size;
        float yaw;
        float pitch;
        float cornerRadius;
        float intensity;
        float2 padding;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex VertexOut clear_coat_vertex(uint vid [[vertex_id]]) {
        const float2 corners[6] = {
            float2(0.0, 0.0), float2(1.0, 0.0), float2(0.0, 1.0),
            float2(0.0, 1.0), float2(1.0, 0.0), float2(1.0, 1.0)
        };
        float2 uv = corners[vid];
        float2 ndc = float2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
        VertexOut out;
        out.position = float4(ndc, 0.0, 1.0);
        out.uv = uv;
        return out;
    }

    fragment float4 clear_coat_fragment(
        VertexOut in [[stage_in]],
        constant ClearCoatUniforms &u [[buffer(0)]]
    ) {
        if (u.intensity <= 0.001 || u.size.x <= 1.0 || u.size.y <= 1.0) {
            return float4(0.0);
        }

        float2 uv = in.uv;
        float2 pos = uv * u.size;
        float2 halfSize = u.size * 0.5;
        float2 q = abs(pos - halfSize) - halfSize + u.cornerRadius;
        float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - u.cornerRadius;

        float mask = 1.0 - smoothstep(-0.75, 0.75, d);
        if (mask <= 0.001) {
            return float4(0.0);
        }

        // Sweep broad satin highlight and crisp glint across the upper artwork.
        float sweep = uv.x + uv.y * 0.32 - 0.66 - sin(u.yaw) * 1.65 - sin(u.pitch) * 0.85;
        float broad = exp(-pow(sweep / 0.30, 2.0));
        float glint = exp(-pow(sweep / 0.055, 2.0));
        float angle = clamp(length(float2(sin(u.yaw), sin(u.pitch))) * 3.0, 0.0, 1.0);

        float artwork = smoothstep(0.025, 0.07, uv.y)
            * (1.0 - smoothstep(0.62, 0.84, uv.y))
            * smoothstep(0.02, 0.06, uv.x)
            * (1.0 - smoothstep(0.94, 0.98, uv.x));

        float rim = (1.0 - smoothstep(0.0, 6.0, -d)) * (0.30 + 0.70 * angle);
        float reflection = artwork * (broad * 0.14 + glint * (0.09 + 0.16 * angle));

        float3 coat = float3(0.92, 0.96, 1.0);
        float3 rgb = (coat * reflection + float3(0.11) * rim) * u.intensity * mask;
        float alpha = clamp((reflection * 0.85 + rim * 0.22) * u.intensity * mask, 0.0, 0.55);

        return float4(rgb, alpha);
    }
    """
}

private struct ClearCoatUniforms {
    var size: SIMD2<Float>
    var yaw: Float
    var pitch: Float
    var cornerRadius: Float
    var intensity: Float
    var padding: SIMD2<Float> = .zero
}

/// Transparent Metal-backed NSView that renders the card clear coat on demand.
final class CardClearCoatNSView: NSView {
    private let metalLayer = CAMetalLayer()

    var yaw: Float = 0
    var pitch: Float = 0
    var cornerRadius: Float = 14
    var intensity: Float = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        metalLayer.device = CardClearCoatPipeline.shared.device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.isOpaque = false
        metalLayer.backgroundColor = NSColor.clear.cgColor
        metalLayer.framebufferOnly = true
        layer = metalLayer
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        updateDrawableSize()
        render()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
        render()
    }

    func update(yaw: Float, pitch: Float, cornerRadius: Float, intensity: Float) {
        let changed = self.yaw != yaw
            || self.pitch != pitch
            || self.cornerRadius != cornerRadius
            || self.intensity != intensity
        guard changed else { return }
        self.yaw = yaw
        self.pitch = pitch
        self.cornerRadius = cornerRadius
        self.intensity = intensity
        render()
    }

    private func updateDrawableSize() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        metalLayer.contentsScale = scale
        let width = max(1, Int(bounds.width * scale))
        let height = max(1, Int(bounds.height * scale))
        if Int(metalLayer.drawableSize.width) != width || Int(metalLayer.drawableSize.height) != height {
            metalLayer.drawableSize = CGSize(width: width, height: height)
        }
    }

    func render() {
        let shared = CardClearCoatPipeline.shared
        guard bounds.width > 1,
              bounds.height > 1,
              let pipeline = shared.pipelineState,
              let queue = shared.commandQueue,
              let drawable = metalLayer.nextDrawable() else {
            return
        }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        guard let commandBuffer = queue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            return
        }

        var uniforms = ClearCoatUniforms(
            size: SIMD2<Float>(Float(bounds.width), Float(bounds.height)),
            yaw: yaw,
            pitch: pitch,
            cornerRadius: cornerRadius,
            intensity: intensity
        )

        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ClearCoatUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        encoder.endEncoding()

        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

struct CardClearCoatOverlay: NSViewRepresentable {
    let yaw: Float
    let pitch: Float
    let cornerRadius: Float
    let intensity: Float

    func makeNSView(context: Context) -> CardClearCoatNSView {
        let view = CardClearCoatNSView(frame: .zero)
        view.update(yaw: yaw, pitch: pitch, cornerRadius: cornerRadius, intensity: intensity)
        return view
    }

    func updateNSView(_ nsView: CardClearCoatNSView, context: Context) {
        nsView.update(yaw: yaw, pitch: pitch, cornerRadius: cornerRadius, intensity: intensity)
    }
}
