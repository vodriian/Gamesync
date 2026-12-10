import CoreMotion
import Metal
import Observation
import QuartzCore
import SwiftUI
import UIKit

/// Streams gentle device tilt (roll/pitch) from CoreMotion on real hardware so physical
/// game cards shimmer naturally in your hand. Gracefully stays at (0, 0) in Simulator.
@MainActor
@Observable
final class CardGyroObserver {
    var yaw: Double = 0
    var pitch: Double = 0

    @ObservationIgnored private let motionManager = CMMotionManager()
    @ObservationIgnored private var isActive = false

    func start() {
        guard !isActive, motionManager.isDeviceMotionAvailable else { return }
        isActive = true
        motionManager.deviceMotionUpdateInterval = 1.0 / 60.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            let clampedRoll = max(-0.28, min(0.28, motion.attitude.roll * 0.45))
            let clampedPitch = max(-0.22, min(0.22, (motion.attitude.pitch - 0.65) * 0.35))
            Task { @MainActor in
                self?.yaw = clampedRoll
                self?.pitch = clampedPitch
            }
        }
    }

    func stop() {
        guard isActive else { return }
        isActive = false
        motionManager.stopDeviceMotionUpdates()
        yaw = 0
        pitch = 0
    }
}

@MainActor
private final class IOSClearCoatPipeline {
    static let shared = IOSClearCoatPipeline()

    let device: (any MTLDevice)?
    let commandQueue: (any MTLCommandQueue)?
    let pipelineState: (any MTLRenderPipelineState)?

    private init() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            self.device = nil
            self.commandQueue = nil
            self.pipelineState = nil
            return
        }
        self.device = device
        self.commandQueue = queue

        do {
            let library = try device.makeLibrary(source: Self.shaderSource, options: nil)
            guard let vertexFn = library.makeFunction(name: "clear_coat_vertex"),
                  let fragmentFn = library.makeFunction(name: "clear_coat_fragment") else {
                self.pipelineState = nil
                return
            }

            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vertexFn
            desc.fragmentFunction = fragmentFn
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            desc.colorAttachments[0].isBlendingEnabled = true
            desc.colorAttachments[0].rgbBlendOperation = .add
            desc.colorAttachments[0].alphaBlendOperation = .add
            desc.colorAttachments[0].sourceRGBBlendFactor = .one
            desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            desc.colorAttachments[0].sourceAlphaBlendFactor = .one
            desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha

            self.pipelineState = try device.makeRenderPipelineState(descriptor: desc)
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

private struct IOSClearCoatUniforms {
    var size: SIMD2<Float>
    var yaw: Float
    var pitch: Float
    var cornerRadius: Float
    var intensity: Float
    var padding: SIMD2<Float> = .zero
}

final class IOSCardClearCoatUIView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    var yaw: Float = 0
    var pitch: Float = 0
    var cornerRadius: Float = 16
    var intensity: Float = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        metalLayer.device = IOSClearCoatPipeline.shared.device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.isOpaque = false
        metalLayer.backgroundColor = UIColor.clear.cgColor
        metalLayer.framebufferOnly = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? traitCollection.displayScale
        metalLayer.contentsScale = max(1, scale)
        let w = max(1, Int(bounds.width * metalLayer.contentsScale))
        let h = max(1, Int(bounds.height * metalLayer.contentsScale))
        if Int(metalLayer.drawableSize.width) != w || Int(metalLayer.drawableSize.height) != h {
            metalLayer.drawableSize = CGSize(width: w, height: h)
        }
        render()
    }

    func update(yaw: Float, pitch: Float, cornerRadius: Float, intensity: Float) {
        let changed = self.yaw != yaw || self.pitch != pitch || self.cornerRadius != cornerRadius || self.intensity != intensity
        guard changed else { return }
        self.yaw = yaw
        self.pitch = pitch
        self.cornerRadius = cornerRadius
        self.intensity = intensity
        render()
    }

    func render() {
        let shared = IOSClearCoatPipeline.shared
        guard bounds.width > 1,
              bounds.height > 1,
              let pipeline = shared.pipelineState,
              let queue = shared.commandQueue,
              let drawable = metalLayer.nextDrawable() else { return }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        guard let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }

        var uniforms = IOSClearCoatUniforms(
            size: SIMD2<Float>(Float(bounds.width), Float(bounds.height)),
            yaw: yaw,
            pitch: pitch,
            cornerRadius: cornerRadius,
            intensity: intensity
        )

        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<IOSClearCoatUniforms>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}

struct IOSCardClearCoatOverlay: UIViewRepresentable {
    let yaw: Float
    let pitch: Float
    let cornerRadius: Float
    let intensity: Float

    func makeUIView(context: Context) -> IOSCardClearCoatUIView {
        let view = IOSCardClearCoatUIView(frame: .zero)
        view.update(yaw: yaw, pitch: pitch, cornerRadius: cornerRadius, intensity: intensity)
        return view
    }

    func updateUIView(_ uiView: IOSCardClearCoatUIView, context: Context) {
        uiView.update(yaw: yaw, pitch: pitch, cornerRadius: cornerRadius, intensity: intensity)
    }
}
