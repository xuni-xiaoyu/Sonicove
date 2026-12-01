import CoreImage
import MetalKit
import QuartzCore
import SwiftUI
import UIKit
import os

// MARK: - Coda 封面流动背景（Metal 实时渲染）
//
// 移植自 Coda（Sources/Coda/Features/Player/NowPlayingFluidBackground.swift）：
// 同一张封面被多层旋转采样成缓慢流动的色块，再叠回被柔化的封面本身，
// 整帧在 GPU 上完成（内联 MSL，不依赖 metallib）。
//
// 与原实现的差异：Coda 用实时频谱（AudioSpectrum）驱动 pulse / energy / melody，
// Sonicove 没有音频分析通道，这里改用同量纲的合成包络（缓慢呼吸 + 细微抖动），
// 视觉节奏接近但不随鼓点起跳。

// MARK: - 配色

struct CodaArtworkColors: Equatable {
    var primary: UIColor
    var secondary: UIColor

    static let fallback = CodaArtworkColors(
        primary: UIColor(red: 0.16, green: 0.16, blue: 0.20, alpha: 1),
        secondary: UIColor(red: 0.09, green: 0.09, blue: 0.12, alpha: 1)
    )
}

enum CodaArtworkPalette {
    private static var cache: [String: CodaArtworkColors] = [:]

    @MainActor
    static func extract(from image: UIImage, cacheKey: String) -> CodaArtworkColors {
        if let cached = cache[cacheKey] { return cached }
        let colors = compute(from: image)
        if cache.count > 200 { cache.removeAll() }
        cache[cacheKey] = colors
        return colors
    }

    private static func compute(from image: UIImage) -> CodaArtworkColors {
        guard let cgImage = image.cgImage else { return .fallback }
        let size = 10
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * size
        var raw = [UInt8](repeating: 0, count: size * size * bytesPerPixel)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(data: &raw, width: size, height: size, bitsPerComponent: 8,
                                      bytesPerRow: bytesPerRow, space: colorSpace, bitmapInfo: bitmapInfo) else {
            return .fallback
        }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        var buckets: [Int: (r: Double, g: Double, b: Double, weight: Double)] = [:]
        for index in stride(from: 0, to: raw.count, by: bytesPerPixel) {
            let r = Double(raw[index]) / 255
            let g = Double(raw[index + 1]) / 255
            let b = Double(raw[index + 2]) / 255
            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let saturation = maxC <= 0 ? 0 : (maxC - minC) / maxC
            let weight = 0.25 + saturation
            let hue = hueDegrees(r: r, g: g, b: b, maxC: maxC, delta: maxC - minC)
            let bucket = Int(hue / 30) % 12
            var entry = buckets[bucket] ?? (0, 0, 0, 0)
            entry.r += r * weight
            entry.g += g * weight
            entry.b += b * weight
            entry.weight += weight
            buckets[bucket] = entry
        }

        let sorted = buckets.values.sorted { $0.weight > $1.weight }
        guard let first = sorted.first, first.weight > 0 else { return .fallback }
        func color(_ v: (r: Double, g: Double, b: Double, weight: Double)) -> UIColor {
            UIColor(red: v.r / v.weight, green: v.g / v.weight, blue: v.b / v.weight, alpha: 1)
        }
        let primary = color(first)
        let secondary = sorted.count > 1 ? color(sorted[1]) : primary

        // 背景要比封面更暗更稳，避免大封面本身的高亮被糊成一片白。
        return CodaArtworkColors(
            primary: primary.darkened(0.42),
            secondary: secondary.darkened(0.62)
        )
    }

    private static func hueDegrees(r: Double, g: Double, b: Double, maxC: Double, delta: Double) -> Double {
        guard delta > 0 else { return 0 }
        var hue: Double
        if maxC == r {
            hue = 60 * ((g - b) / delta).truncatingRemainder(dividingBy: 6)
        } else if maxC == g {
            hue = 60 * ((b - r) / delta + 2)
        } else {
            hue = 60 * ((r - g) / delta + 4)
        }
        if hue < 0 { hue += 360 }
        return hue
    }
}

private extension UIColor {
    func darkened(_ amount: CGFloat) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return self }
        return UIColor(hue: h, saturation: min(1, s * 1.05), brightness: max(0, b * (1 - amount)), alpha: a)
    }
}

// MARK: - 运动包络

struct CodaFluidMotion {
    private(set) var time: Double = 0
    private(set) var pulse: Double = 0
    private(set) var energy: Double = 0
    private(set) var melody: Double = 0
    private(set) var melodyPulse: Double = 0
    private(set) var detail: Double = 0

    mutating func advance(delta: Double, bass: Double, lowerMid: Double,
                          mid: Double = 0, high: Double = 0,
                          bassOnset: Double = 0, melodyOnset: Double = 0) {
        guard delta.isFinite else { return }
        let dt = min(max(delta, 0), 0.1)
        guard dt > 0 else { return }
        let bass = clamp01(bass), lowerMid = clamp01(lowerMid)
        let mid = clamp01(mid), high = clamp01(high)
        pulse = max(clamp01(bassOnset), pulse * exp(-dt / 0.23))
        melodyPulse = max(clamp01(melodyOnset), melodyPulse * exp(-dt / 0.28))
        let melodicSample = lowerMid * 0.35 + mid * 0.65
        melody += (melodicSample - melody) * (1 - exp(-dt / (melodicSample > melody ? 0.22 : 0.65)))
        detail += (high - detail) * (1 - exp(-dt / (high > detail ? 0.18 : 0.40)))
        let overall = bass * 0.55 + lowerMid * 0.20 + mid * 0.20 + high * 0.05
        energy += (overall - energy) * (1 - exp(-dt / (overall > energy ? 0.06 : 0.24)))
        time += dt * (1 + energy * 0.20 + pulse * 0.25)
    }

    mutating func silence() {
        pulse = 0
        energy = 0
        melody = 0
        melodyPulse = 0
        detail = 0
    }

    private func clamp01(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }
}

// MARK: - 渲染器

final class CodaArtworkFlowRenderer: @unchecked Sendable {
    private static let preparation = Task.detached(priority: .userInitiated) { CodaArtworkFlowRenderer() }
    static func prepared() async -> CodaArtworkFlowRenderer { await preparation.value }

    let device: MTLDevice?
    let queue: MTLCommandQueue?
    private let pipeline: MTLRenderPipelineState?
    private let slots = DispatchSemaphore(value: 3)
    private static let logger = Logger(subsystem: "com.sonicove.app", category: "CodaArtworkFlow")

    struct Uniforms {
        var size: SIMD2<Float>
        var time: Float
        var pulse: Float
        var energy: Float
        var darkness: Float
        var blend: Float
        var contrast: Float
        var melody: Float = 0
        var detail: Float = 0
        var melodyPulse: Float = 0
    }

    private init() {
        let device = MTLCreateSystemDefaultDevice()
        self.device = device
        queue = device?.makeCommandQueue()
        do {
            let library = try device?.makeLibrary(source: Self.shader, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library?.makeFunction(name: "artworkFlowVertex")
            descriptor.fragmentFunction = library?.makeFunction(name: "artworkFlowFragment")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipeline = try device?.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            pipeline = nil
            Self.logger.error("流动背景管线创建失败：\(error.localizedDescription, privacy: .public)")
        }
    }

    var isAvailable: Bool { pipeline != nil && queue != nil }

    @discardableResult
    func render(target: MTLTexture, current: MTLTexture, previous: MTLTexture?,
                uniforms: Uniforms) -> MTLCommandBuffer? {
        guard let pipeline, let queue, slots.wait(timeout: .now()) == .success else { return nil }
        guard let command = queue.makeCommandBuffer() else { slots.signal(); return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else {
            slots.signal()
            return nil
        }
        var uniforms = uniforms
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(current, index: 0)
        encoder.setFragmentTexture(previous ?? current, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        let slots = slots
        command.addCompletedHandler { _ in slots.signal() }
        command.commit()
        return command
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Vertex { float4 position [[position]]; float2 uv; };
    struct Uniforms {
        float2 size;
        float time, pulse, energy, darkness, blend, contrast;
        float melody, detail, melodyPulse;
    };
    vertex Vertex artworkFlowVertex(uint id [[vertex_id]]) {
        float2 p = float2((id << 1) & 2, id & 2);
        return { float4(p * 2.0 - 1.0, 0.0, 1.0), float2(p.x, 1.0 - p.y) };
    }
    float2 rotatePoint(float2 p, float angle) {
        float s = sin(angle), c = cos(angle);
        return float2(c * p.x + s * p.y, c * p.y - s * p.x);
    }
    float3 coverLayers(texture2d<float> image, float2 uv, constant Uniforms &u) {
        constexpr sampler sampling(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 point = (uv - 0.5) * u.size;
        float side = max(u.size.x, u.size.y);
        float t = u.time;
        float zoom = 1.0 + u.pulse * 0.16 + u.energy * 0.025 + u.melodyPulse * 0.07;
        float2 base = rotatePoint(point, t * 0.065) / (length(u.size) * zoom) + 0.5;
        float3 color = image.sample(sampling, base).rgb;
        for (uint i = 1; i < 3; ++i) {
            float angle = i == 1 ? -t * 0.085 + 1.7 : t * 0.055 + 3.8;
            float2 offset = i == 1 ? float2(-0.36, -0.27) : float2(0.32, 0.30);
            offset += float2(sin(t * 0.09 + i), cos(t * 0.07 + i)) * (0.12 + u.melody * 0.06);
            float2 sampleUV = rotatePoint(point / (side * zoom) - offset, angle) + 0.5;
            float edge = min(min(sampleUV.x, sampleUV.y), min(1.0 - sampleUV.x, 1.0 - sampleUV.y));
            float alpha = smoothstep(0.0, 0.24, edge) * 0.78;
            color = mix(color, image.sample(sampling, sampleUV).rgb, alpha);
        }
        return color;
    }
    float3 artworkComposition(texture2d<float> image, float2 screenUV, float2 flowUV, constant Uniforms &u) {
        constexpr sampler sampling(coord::normalized, address::clamp_to_edge, filter::linear);
        float3 flow = coverLayers(image, flowUV, u);
        float2 imageSize = float2(image.get_width(), image.get_height());
        float shortSide = min(u.size.x, u.size.y);
        float2 motifSize = imageSize / max(imageSize.x, imageSize.y) * shortSide * 1.42;
        float wide = smoothstep(1.0, 1.6, u.size.x / u.size.y);
        float2 center = float2(mix(0.5, 0.65, wide), 0.48);
        float t = u.time;
        float2 drift = float2(sin(t * 0.27) * 0.085, sin(t * 0.21) * 0.055) * shortSide;
        float tilt = sin(t * 0.19) * 0.11;
        float breathing = 1.0 + u.pulse * 0.055;
        float2 point = (screenUV - center) * u.size - drift;
        float2 motifUV = rotatePoint(point, tilt) / (motifSize * breathing) + 0.5;
        float2 margin = min(motifUV, 1.0 - motifUV);
        float2 feather = smoothstep(float2(0.0), float2(0.18), margin);
        return mix(flow, image.sample(sampling, motifUV).rgb, 0.54 * feather.x * feather.y);
    }
    fragment float4 artworkFlowFragment(Vertex v [[stage_in]],
        constant Uniforms &u [[buffer(0)]], texture2d<float> current [[texture(0)]],
        texture2d<float> previous [[texture(1)]]) {
        float2 uv = v.uv;
        float2 p = uv - 0.5;
        float t = u.time;
        float fold = 0.065 + u.energy * 0.025 + u.pulse * 0.10 + u.melody * 0.06 + u.melodyPulse * 0.045;
        uv += float2(sin(p.y * 7.0 + t * 0.31), cos(p.x * 6.0 - t * 0.27)) * (u.detail * 0.008);
        uv += float2(sin(p.y * 4.8 + t * 0.13), cos(p.x * 4.1 - t * 0.11)) * fold;
        uv = rotatePoint(uv - 0.5, sin(t * 0.10) * 0.13 + u.pulse * 0.065) * 0.84 + 0.5;
        float3 color;
        if (u.blend >= 0.999) color = artworkComposition(current, v.uv, uv, u);
        else if (u.blend <= 0.001) color = artworkComposition(previous, v.uv, uv, u);
        else color = mix(artworkComposition(previous, v.uv, uv, u),
                         artworkComposition(current, v.uv, uv, u), u.blend);
        float luminance = dot(color, float3(0.299, 0.587, 0.114));
        color = clamp(luminance + (color - luminance) * 1.65, 0.0, 1.0);
        color *= mix(0.98, 0.73, u.darkness);
        float peak = max(color.r, max(color.g, color.b));
        float brightness = dot(color, float3(0.299, 0.587, 0.114));
        float colorAllowance = 0.65 * (1.0 - u.darkness) * (1.0 - u.contrast);
        float highlight = mix(peak, brightness, colorAllowance);
        float ceiling = mix(0.80, 0.68, u.darkness) - u.contrast * 0.10;
        color *= min(1.0, ceiling / max(highlight, 0.001));
        float lightBottomShade = smoothstep(0.55, 1.0, v.uv.y) * 0.05;
        float darkBottomShade = smoothstep(0.15, 1.0, v.uv.y) * 0.14;
        float bottomShade = mix(lightBottomShade, darkBottomShade, u.darkness);
        float edgeShade = smoothstep(0.28, 0.75, length(p)) * (0.10 * u.darkness);
        color *= 1.0 - bottomShade - edgeShade - u.contrast * 0.10;
        float noise = fract(52.9829189 * fract(dot(v.position.xy,
            float2(0.06711056, 0.00583715)))) - 0.5;
        color = clamp(max(color, 0.015) + noise / 255.0, 0.0, 1.0);
        return float4(color, 1.0);
    }
    """
}

// MARK: - 纹理准备与缓存

enum CodaArtworkFlowPreparation {
    private static let context = CIContext(options: [
        .cacheIntermediates: false, .workingFormat: CIFormat.RGBAh.rawValue
    ])

    private static func softenedImage(_ image: CGImage) -> CIImage {
        let fit = min(1, 320 / CGFloat(max(image.width, image.height)))
        let width = max(1, (CGFloat(image.width) * fit).rounded())
        let height = max(1, (CGFloat(image.height) * fit).rounded())
        let source = CIImage(cgImage: image).transformed(by: CGAffineTransform(
            scaleX: width / CGFloat(image.width), y: height / CGFloat(image.height)))
        return source.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [
            kCIInputRadiusKey: 14.0
        ]).cropped(to: source.extent)
    }

    static func texture(_ image: CGImage, renderer: CodaArtworkFlowRenderer) -> MTLTexture? {
        guard let device = renderer.device else { return nil }
        let softened = softenedImage(image)
        let width = max(1, Int(ceil(softened.extent.width)))
        let height = max(1, Int(ceil(softened.extent.height)))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float,
                                                                  width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        let rowBytes = width * 8
        var pixels = [UInt16](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { bytes in
            guard let address = bytes.baseAddress else { return }
            context.render(softened, toBitmap: address, rowBytes: rowBytes,
                           bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .RGBAh,
                           colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                            withBytes: address, bytesPerRow: rowBytes)
        }
        return texture
    }
}

actor CodaArtworkTextureCache {
    static let shared = CodaArtworkTextureCache()
    private var tasks: [String: Task<MTLTexture?, Never>] = [:]
    private var order: [String] = []

    func texture(for image: CGImage, key: String?, renderer: CodaArtworkFlowRenderer) async -> MTLTexture? {
        let key = key.map { "\($0):\(image.width)x\(image.height)" }
        if let key, let task = tasks[key] { return await task.value }
        let task = Task.detached(priority: .userInitiated) {
            CodaArtworkFlowPreparation.texture(image, renderer: renderer)
        }
        if let key {
            tasks[key] = task
            order.append(key)
            while order.count > 4 { tasks.removeValue(forKey: order.removeFirst()) }
        }
        let texture = await task.value
        if texture == nil, let key {
            tasks.removeValue(forKey: key)
            order.removeAll { $0 == key }
        }
        return texture
    }
}

// MARK: - 帧提交

final class CodaFluidFrameProducer: @unchecked Sendable {
    struct Frame: @unchecked Sendable {
        let surface: CAMetalLayer
        let renderer: CodaArtworkFlowRenderer
        let current: MTLTexture
        let previous: MTLTexture?
        let uniforms: CodaArtworkFlowRenderer.Uniforms

        func draw() {
            guard let drawable = surface.nextDrawable() else { return }
            renderer.render(target: drawable.texture, current: current,
                            previous: previous, uniforms: uniforms)
            drawable.present()
        }
    }

    private let queue = DispatchQueue(label: "com.sonicove.app.artwork-flow", qos: .userInitiated,
                                     autoreleaseFrequency: .workItem)
    private let available = DispatchSemaphore(value: 1)

    @discardableResult
    func submit(_ frame: @escaping @Sendable () -> Void) -> Bool {
        guard available.wait(timeout: .now()) == .success else { return false }
        queue.async { [self] in
            defer { available.signal() }
            frame()
        }
        return true
    }
}

// MARK: - 原生视图

@MainActor
private final class CodaFluidLinkTarget: NSObject {
    weak var view: CodaFluidBackgroundView?
    @objc func step(_ link: CADisplayLink) { view?.step(link) }
}

@MainActor
final class CodaFluidBackgroundView: UIView {
    private var renderer: CodaArtworkFlowRenderer?
    private var surface: CAMetalLayer?
    private let producer = CodaFluidFrameProducer()
    private let fallback = CAGradientLayer()
    private let target = CodaFluidLinkTarget()
    private var initialization: Task<Void, Never>?
    private var pendingArtwork: (image: CGImage, id: ObjectIdentifier, key: String?)?
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval?
    private var running = false
    private var needsFrame = false
    private var reducedMotion = false
    private var motion = CodaFluidMotion()
    private var artworkID: ObjectIdentifier?
    private var preparation: Task<Void, Never>?
    private var current: MTLTexture?
    private var previous: MTLTexture?
    private var transitionStart: CFTimeInterval?
    private var dark: Float = 1
    private var targetDark: Float = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false
        layer.addSublayer(fallback)
        NotificationCenter.default.addObserver(self, selector: #selector(suspendRendering),
                                              name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resumeRendering),
                                              name: UIApplication.didBecomeActiveNotification, object: nil)
        target.view = self
        initialization = Task { [weak self] in
            let renderer = await CodaArtworkFlowRenderer.prepared()
            guard !Task.isCancelled, let self, renderer.isAvailable else { return }
            self.renderer = renderer
            let surface = CAMetalLayer()
            surface.device = renderer.device
            surface.pixelFormat = .bgra8Unorm
            surface.framebufferOnly = true
            surface.isOpaque = true
            surface.isHidden = true
            surface.presentsWithTransaction = false
            self.layer.addSublayer(surface)
            self.surface = surface
            self.layoutSurface()
            if let pending = self.pendingArtwork {
                self.pendingArtwork = nil
                self.prepare(pending.image, id: pending.id, key: pending.key)
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit {
        NotificationCenter.default.removeObserver(self)
        link?.invalidate()
        initialization?.cancel()
        preparation?.cancel()
    }

    @objc private func suspendRendering() {
        link?.invalidate()
        link = nil
        lastTime = nil
    }

    @objc private func resumeRendering() {
        lastTime = nil
        updateLink()
        drawFrame()
    }

    func update(artwork: UIImage?, artworkKey: String?, colors: CodaArtworkColors,
                running: Bool, dark: Bool, reduceMotion: Bool) {
        let redraw = self.running != running || self.reducedMotion != reduceMotion
            || (reduceMotion && targetDark != (dark ? 1 : 0))
        self.running = running
        self.reducedMotion = reduceMotion
        targetDark = dark ? 1 : 0
        if reduceMotion || window == nil { self.dark = targetDark }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fallback.colors = [colors.primary.cgColor, colors.secondary.cgColor]
        fallback.startPoint = .zero
        fallback.endPoint = CGPoint(x: 1, y: 1)
        fallback.opacity = dark ? 0.73 : 0.98
        CATransaction.commit()
        if let artwork, let cgImage = artwork.cgImage {
            let id = ObjectIdentifier(artwork)
            if id != artworkID {
                artworkID = id
                if renderer != nil { prepare(cgImage, id: id, key: artworkKey) }
                else { pendingArtwork = (cgImage, id, artworkKey) }
            }
        }
        if !running { motion.silence() }
        if reduceMotion { previous = nil; transitionStart = nil }
        updateLink()
        if redraw { drawFrame() }
    }

    private func prepare(_ image: CGImage, id: ObjectIdentifier, key: String?) {
        preparation?.cancel()
        guard let renderer else { return }
        preparation = Task { [weak self] in
            let texture = await CodaArtworkTextureCache.shared.texture(for: image, key: key, renderer: renderer)
            guard !Task.isCancelled, let self, self.artworkID == id, let texture else { return }
            self.previous = self.reducedMotion ? nil : self.current
            self.current = texture
            self.transitionStart = self.previous == nil ? nil : CACurrentMediaTime()
            self.updateLink()
            self.drawFrame()
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }
    override func layoutSubviews() { super.layoutSubviews(); layoutSurface() }
    override func didMoveToWindow() { super.didMoveToWindow(); updateLink(); drawFrame() }

    private func layoutSurface() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if fallback.frame != bounds { fallback.frame = bounds }
        if surface?.frame != bounds { surface?.frame = bounds }
        CATransaction.commit()
        guard let surface, bounds.width > 0, bounds.height > 0 else { return }
        let limit: CGFloat = ProcessInfo.processInfo.isLowPowerModeEnabled ? 640 : 960
        let fit = min(1, limit / max(bounds.width, bounds.height))
        let size = CGSize(width: max(1, (bounds.width * fit).rounded()),
                          height: max(1, (bounds.height * fit).rounded()))
        guard surface.drawableSize != size else { return }
        surface.drawableSize = size
        drawFrame()
    }

    private func updateLink() {
        guard UIApplication.shared.applicationState != .background else {
            suspendRendering()
            return
        }
        guard window != nil, surface != nil, current != nil,
              running || needsFrame || previous != nil || abs(dark - targetDark) > 0.001 else {
            link?.invalidate()
            link = nil
            lastTime = nil
            return
        }
        guard link == nil else { return }
        let display = CADisplayLink(target: target, selector: #selector(CodaFluidLinkTarget.step(_:)))
        display.preferredFramesPerSecond = 30
        display.add(to: .main, forMode: .common)
        link = display
    }

    fileprivate func step(_ display: CADisplayLink) {
        let now = CACurrentMediaTime()
        guard let lastTime else { self.lastTime = now; return }
        guard now - lastTime >= 1.0 / 32 else { return }
        let delta = min(now - lastTime, 0.1)
        self.lastTime = now
        dark += (targetDark - dark) * Float(1 - exp(-delta / 0.25))
        if running {
            // 合成包络：低频呼吸 + 高频细节，量纲与 Coda 的频谱一致（0…1）。
            let t = now
            let bass = 0.30 + 0.22 * (0.5 + 0.5 * sin(t * 0.55))
            let lowerMid = 0.16 + 0.10 * (0.5 + 0.5 * sin(t * 0.37 + 0.9))
            let mid = 0.12 + 0.10 * (0.5 + 0.5 * sin(t * 0.71 + 2.1))
            let high = 0.08 + 0.08 * (0.5 + 0.5 * sin(t * 1.30 + 3.3))
            motion.advance(delta: delta, bass: bass, lowerMid: lowerMid,
                           mid: mid, high: high, bassOnset: 0, melodyOnset: 0)
        }
        drawFrame()
        updateLink()
    }

    private func drawFrame() {
        guard UIApplication.shared.applicationState != .background else { return }
        guard window != nil, let renderer, let surface, let current,
              bounds.width > 0, bounds.height > 0 else { return }
        let blend = transitionStart.map { min(1, max(0, (CACurrentMediaTime() - $0) / 0.6)) } ?? 1
        let uniforms = CodaArtworkFlowRenderer.Uniforms(
            size: SIMD2(Float(bounds.width), Float(bounds.height)),
            time: Float(motion.time), pulse: Float(motion.pulse), energy: Float(motion.energy),
            darkness: dark, blend: Float(blend * blend * (3 - 2 * blend)), contrast: 0,
            melody: Float(motion.melody), detail: Float(motion.detail), melodyPulse: Float(motion.melodyPulse))
        let previous = previous
        if surface.isHidden {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            surface.isHidden = false
            CATransaction.commit()
        }
        let frame = CodaFluidFrameProducer.Frame(surface: surface, renderer: renderer,
                                                 current: current, previous: previous, uniforms: uniforms)
        needsFrame = !producer.submit { frame.draw() }
        if needsFrame { updateLink() }
        if blend >= 1 { self.previous = nil; transitionStart = nil }
    }
}

// MARK: - SwiftUI 包装

struct CodaFluidBackground: UIViewRepresentable {
    let artwork: UIImage?
    let artworkKey: String?
    let colors: CodaArtworkColors
    let playing: Bool

    func makeUIView(context: Context) -> CodaFluidBackgroundView {
        let view = CodaFluidBackgroundView(frame: .zero)
        apply(to: view)
        return view
    }

    func updateUIView(_ view: CodaFluidBackgroundView, context: Context) {
        apply(to: view)
    }

    private func apply(to view: CodaFluidBackgroundView) {
        view.update(artwork: artwork, artworkKey: artworkKey, colors: colors,
                    running: playing, dark: true,
                    reduceMotion: UIAccessibility.isReduceMotionEnabled)
    }
}
