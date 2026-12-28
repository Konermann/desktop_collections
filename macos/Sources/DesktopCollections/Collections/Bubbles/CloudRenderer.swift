import Metal
import QuartzCore

/// Draws the bubbles with the graphics card, which takes less than a millisecond for a usual window.
final class CloudRenderer {
    struct Light {
        var isDark = false
        var pointer = CGPoint.zero
        /// How much light comes from the pointer instead of the top left.
        var share = 0.0
        /// How far the outlines come closer to the pointer.
        var pull = 0.0
        /// How much light the bubbles reflect.
        var shine = 1.0
        /// The time for the streams of color inside the bubbles.
        var time = 0.0
    }

    /// The same as in the shader.
    private struct Page {
        var size: SIMD2<Float>
        var pointer: SIMD2<Float>
        var scale: Float
        var dark: Float
        var pull: Float
        var shine: Float
        var time: Float
        var bubbleCount: UInt32
        var unused = SIMD2<Float>()
    }

    /// Compiles the shader when somebody needs it for the first time. macOS keeps the result.
    static let shared = CloudRenderer()

    /// Starts with that while the rest of the settings window is still on its way.
    static func prepare() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = shared
        }
    }

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private var numbers: [SIMD4<Float>] = []

    private init?() {
        let descriptor = MTLRenderPipelineDescriptor()
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: CloudShader.source, options: nil) else {
            return nil
        }
        descriptor.vertexFunction = library.makeFunction(name: "cloudVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "cloudFragment")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else {
            return nil
        }
        (self.device, self.queue, self.pipeline) = (device, queue, pipeline)
    }

    func makeLayer() -> CAMetalLayer {
        let layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.isOpaque = false
        // The apps are layers of their own, and have to arrive in the same frame as their bubble.
        layer.presentsWithTransaction = true
        return layer
    }

    /// Shows the bubbles in a layer, together with all other changes of the current transaction.
    func draw(_ clouds: [BubbleCloud], _ light: Light, in layer: CAMetalLayer) {
        let size = layer.bounds.size, scale = layer.contentsScale
        let pixels = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        guard pixels.width >= 1, pixels.height >= 1 else {
            return
        }
        if layer.drawableSize != pixels {
            layer.drawableSize = pixels
        }
        guard let drawable = layer.nextDrawable(),
              let buffer = encode(clouds, light, size: size, scale: scale, into: drawable.texture) else {
            return
        }
        buffer.commit()
        buffer.waitUntilScheduled()
        drawable.present()
    }

    /// The same as a picture, for everything that is not on a display.
    func picture(of clouds: [BubbleCloud], _ light: Light, size: CGSize, scale: CGFloat) -> CGImage? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: max(Int((size.width * scale).rounded()), 1),
            height: max(Int((size.height * scale).rounded()), 1),
            mipmapped: false
        )
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor),
              let buffer = encode(clouds, light, size: size, scale: scale, into: texture),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            return nil
        }
        buffer.commit()
        buffer.waitUntilCompleted()
        let context = CGContext(
            data: nil, width: texture.width, height: texture.height, bitsPerComponent: 8, bytesPerRow: texture.width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )
        guard let context, let bytes = context.data else {
            return nil
        }
        let area = MTLRegionMake2D(0, 0, texture.width, texture.height)
        texture.getBytes(bytes, bytesPerRow: context.bytesPerRow, from: area, mipmapLevel: 0)
        return context.makeImage()
    }

    private func encode(
        _ clouds: [BubbleCloud], _ light: Light, size: CGSize, scale: CGFloat, into texture: MTLTexture
    ) -> MTLCommandBuffer? {
        numbers.removeAll(keepingCapacity: true)
        clouds.forEach { $0.write(to: &numbers, light) }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else {
            return nil
        }
        defer { encoder.endEncoding() }
        guard !clouds.isEmpty else {
            return buffer
        }
        let length = numbers.count * MemoryLayout<SIMD4<Float>>.stride
        if length < 4_096 {
            // Metal keeps a copy of so few numbers in the command itself.
            encoder.setFragmentBytes(numbers, length: length, index: 1)
        } else if let data = device.makeBuffer(bytes: numbers, length: length) {
            encoder.setFragmentBuffer(data, offset: 0, index: 1)
        } else {
            return buffer
        }
        var page = Page(
            size: SIMD2(Float(size.width), Float(size.height)),
            pointer: SIMD2(Float(light.pointer.x), Float(light.pointer.y)),
            scale: Float(scale),
            dark: light.isDark ? 1 : 0,
            pull: Float(light.pull),
            shine: Float(light.shine),
            time: Float(light.time),
            bubbleCount: UInt32(clouds.count)
        )
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&page, length: MemoryLayout<Page>.stride, index: 0)
        encoder.setFragmentBytes(&page, length: MemoryLayout<Page>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        return buffer
    }
}
