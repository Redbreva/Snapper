import BBCFrame
import Metal
import MetalKit
import simd
import SnapperCore

enum DisplayMode: Int, CaseIterable {
    case modern = 0
    case micro = 1

    var title: String {
        switch self {
        case .modern: return "HI-RES"
        case .micro: return "BBC"
        }
    }
}

struct BackdropUniforms {
    var params = SIMD4<Float>(0, 0, 0, 0) // x: time, y: mood, z: energized, w: dying
    var res = SIMD4<Float>(1024, 768, 0, 0)
    var lightPos: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                   SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) =
        (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)
    var lightCol: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                   SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) =
        (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)

    mutating func setLight(_ i: Int, pos: SIMD4<Float>, col: SIMD4<Float>) {
        switch i {
        case 0: lightPos.0 = pos; lightCol.0 = col
        case 1: lightPos.1 = pos; lightCol.1 = col
        case 2: lightPos.2 = pos; lightCol.2 = col
        case 3: lightPos.3 = pos; lightCol.3 = col
        case 4: lightPos.4 = pos; lightCol.4 = col
        case 5: lightPos.5 = pos; lightCol.5 = col
        case 6: lightPos.6 = pos; lightCol.6 = col
        case 7: lightPos.7 = pos; lightCol.7 = col
        default: break
        }
    }
}

struct CompositeUniforms {
    var flash = SIMD4<Float>(1, 0.9, 0.5, 0)
    var shake = SIMD4<Float>(0, 0, 1.24, 0.34) // z: threshold, w: bloom strength
}

final class FrameData {
    var playfieldRGBA = [UInt8](repeating: 0, count: MazeCanvas.width * MazeCanvas.height * 4)
    var showPlayfield = false
    var backdrop: BackdropUniforms?
    var mazeFlashWhite = false
    var world: [SpriteInstance] = []
    var worldAdditive: [SpriteInstance] = []
    var hud: [SpriteInstance] = []
    var overlay: [SpriteInstance] = []
    var worldXform = SIMD4<Float>(0, 0, 1.0 / 1024.0, 1.0 / 768.0)
    var hudXform = SIMD4<Float>(0, 0, 1.0 / 1024.0, 1.0 / 768.0)
    var overlayXform = SIMD4<Float>(0, 0, 1.0 / 1024.0, 1.0 / 832.0)
    var picturePx = SIMD4<Float>(0, 0, 1024, 768)
    var composite = CompositeUniforms()
    /// The title page: the picture is blurred a little behind the lettering.
    var soft = false

    func reset() {
        showPlayfield = false
        backdrop = nil
        mazeFlashWhite = false
        world.removeAll(keepingCapacity: true)
        worldAdditive.removeAll(keepingCapacity: true)
        hud.removeAll(keepingCapacity: true)
        overlay.removeAll(keepingCapacity: true)
        composite = CompositeUniforms()
        soft = false
    }
}

final class Renderer {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let atlas: Atlas
    let outputFormat: MTLPixelFormat = .bgra8Unorm_srgb
    let hdrFormat: MTLPixelFormat = .rgba16Float

    private let playfieldTex: MTLTexture
    private let mazeTexNormal: MTLTexture
    private let mazeTexFlash: MTLTexture

    private let backdropPSO: MTLRenderPipelineState
    private let mazeLayerPSO: MTLRenderPipelineState
    private let hdrSpritePSO: MTLRenderPipelineState
    private let hdrAdditivePSO: MTLRenderPipelineState
    private let prefilterPSO: MTLRenderPipelineState
    private let downPSO: MTLRenderPipelineState
    private let upPSO: MTLRenderPipelineState
    private let compositePSO: MTLRenderPipelineState
    private let playfieldPSO: MTLRenderPipelineState
    private let outputSpritePSO: MTLRenderPipelineState

    private let titleBlur: TitleBlur
    private let nearestSampler: MTLSamplerState
    private let linearSampler: MTLSamplerState

    private var sceneTex: MTLTexture?
    private var bloomTex: [MTLTexture] = []
    private var sceneSize = (w: 0, h: 0)

    private let maxInstances = 24_000
    private var buffers: [MTLBuffer] = []
    private var bufferIdx = 0
    private let frameSemaphore = DispatchSemaphore(value: 3)

    init?(device: MTLDevice, canvas: MazeCanvas = MazeCanvas()) {
        self.device = device
        guard let queue = device.makeCommandQueue(),
              let atlas = Atlas(device: device),
              let lib = try? device.makeLibrary(source: Shaders.source, options: nil) else {
            return nil
        }
        self.queue = queue
        titleBlur = TitleBlur(device: device)
        self.atlas = atlas

        // Authentic MODE 2 playfield texture
        let pDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm_srgb, width: MazeCanvas.width, height: MazeCanvas.height, mipmapped: false
        )
        pDesc.usage = [.shaderRead]
        guard let pTex = device.makeTexture(descriptor: pDesc) else { return nil }
        self.playfieldTex = pTex

        // Sculpted 2027 Hi-Res maze textures (640x1024 RGBA)
        func makeMazeTex(flashWhite: Bool) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm_srgb,
                width: HiResArtwork.mazeTexW,
                height: HiResArtwork.mazeTexH,
                mipmapped: false
            )
            d.usage = [.shaderRead]
            guard let t = device.makeTexture(descriptor: d) else { return nil }
            let data = HiResArtwork.renderMazeTexture(canvas: canvas, flashWhite: flashWhite)
            t.replace(region: MTLRegionMake2D(0, 0, HiResArtwork.mazeTexW, HiResArtwork.mazeTexH), mipmapLevel: 0, withBytes: data, bytesPerRow: HiResArtwork.mazeTexW * 4)
            return t
        }
        guard let mNorm = makeMazeTex(flashWhite: false),
              let mFlash = makeMazeTex(flashWhite: true) else { return nil }
        self.mazeTexNormal = mNorm
        self.mazeTexFlash = mFlash

        func fsPSO(_ frag: String, format: MTLPixelFormat, alphaBlend: Bool = false) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "fullscreenVertex")
            d.fragmentFunction = lib.makeFunction(name: frag)
            let att = d.colorAttachments[0]!
            att.pixelFormat = format
            if alphaBlend {
                att.isBlendingEnabled = true
                att.rgbBlendOperation = .add
                att.alphaBlendOperation = .add
                att.sourceRGBBlendFactor = .one
                att.destinationRGBBlendFactor = .oneMinusSourceAlpha
                att.sourceAlphaBlendFactor = .one
                att.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: d)
        }

        func spPSO(format: MTLPixelFormat, additive: Bool) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "sprite_vert")
            d.fragmentFunction = lib.makeFunction(name: "sprite_frag")
            let att = d.colorAttachments[0]!
            att.pixelFormat = format
            att.isBlendingEnabled = true
            att.rgbBlendOperation = .add
            att.alphaBlendOperation = .add
            att.sourceRGBBlendFactor = .one
            att.destinationRGBBlendFactor = additive ? .one : .oneMinusSourceAlpha
            att.sourceAlphaBlendFactor = .one
            att.destinationAlphaBlendFactor = additive ? .one : .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: d)
        }

        guard let bp = fsPSO("maze_backdrop_frag", format: hdrFormat),
              let mp = fsPSO("maze_layer_frag", format: hdrFormat, alphaBlend: true),
              let hs = spPSO(format: hdrFormat, additive: false),
              let ha = spPSO(format: hdrFormat, additive: true),
              let pf = fsPSO("bloom_prefilter_frag", format: hdrFormat),
              let dn = fsPSO("bloom_down_frag", format: hdrFormat),
              let up = fsPSO("bloom_up_frag", format: hdrFormat),
              let cp = fsPSO("composite_frag", format: outputFormat),
              let pl = fsPSO("playfield_frag", format: outputFormat),
              let os = spPSO(format: outputFormat, additive: false) else {
            return nil
        }

        backdropPSO = bp
        mazeLayerPSO = mp
        hdrSpritePSO = hs
        hdrAdditivePSO = ha
        prefilterPSO = pf
        downPSO = dn
        upPSO = up
        compositePSO = cp
        playfieldPSO = pl
        outputSpritePSO = os

        let nDesc = MTLSamplerDescriptor()
        nDesc.minFilter = .nearest; nDesc.magFilter = .nearest
        nDesc.sAddressMode = .clampToEdge; nDesc.tAddressMode = .clampToEdge
        let lDesc = MTLSamplerDescriptor()
        lDesc.minFilter = .linear; lDesc.magFilter = .linear
        lDesc.sAddressMode = .clampToEdge; lDesc.tAddressMode = .clampToEdge
        self.nearestSampler = device.makeSamplerState(descriptor: nDesc)!
        self.linearSampler = device.makeSamplerState(descriptor: lDesc)!

        for _ in 0..<3 {
            guard let buf = device.makeBuffer(length: maxInstances * MemoryLayout<SpriteInstance>.stride, options: .storageModeShared) else { return nil }
            buffers.append(buf)
        }
    }

    private func ensureHDRTargets(width: Int, height: Int) {
        let w = max(64, width), h = max(64, height)
        if sceneSize.w == w && sceneSize.h == h && sceneTex != nil && bloomTex.count == 4 { return }
        sceneSize = (w, h)
        func mk(_ tw: Int, _ th: Int) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: hdrFormat, width: max(1, tw), height: max(1, th), mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)!
        }
        sceneTex = mk(w, h)
        bloomTex = [mk(w / 2, h / 2), mk(w / 4, h / 4), mk(w / 8, h / 8), mk(w / 16, h / 16)]
    }

    func render(frame: FrameData, to target: MTLTexture, commandBuffer cb: MTLCommandBuffer, useSemaphore: Bool = true) {
        if useSemaphore {
            frameSemaphore.wait()
            cb.addCompletedHandler { [weak self] _ in self?.frameSemaphore.signal() }
        }

        let buf = buffers[bufferIdx]
        bufferIdx = (bufferIdx + 1) % buffers.count
        let ptr = buf.contents().bindMemory(to: SpriteInstance.self, capacity: maxInstances)
        var cursor = 0

        func encode(_ enc: MTLRenderCommandEncoder, pso: MTLRenderPipelineState, items: [SpriteInstance], xform: SIMD4<Float>, viewport: MTLViewport, sampler: MTLSamplerState) {
            guard !items.isEmpty else { return }
            let count = min(items.count, maxInstances - cursor)
            guard count > 0 else { return }
            items.withUnsafeBufferPointer { src in
                ptr.advanced(by: cursor).update(from: src.baseAddress!, count: count)
            }
            var xf = xform
            enc.setViewport(viewport)
            enc.setRenderPipelineState(pso)
            enc.setVertexBuffer(buf, offset: cursor * MemoryLayout<SpriteInstance>.stride, index: 0)
            enc.setVertexBytes(&xf, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            enc.setFragmentTexture(atlas.texture, index: 0)
            enc.setFragmentSamplerState(sampler, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: count)
            cursor += count
        }

        let fullVP = MTLViewport(originX: 0, originY: 0, width: Double(target.width), height: Double(target.height), znear: 0, zfar: 1)
        let picVP = MTLViewport(
            originX: Double(frame.picturePx.x),
            originY: Double(frame.picturePx.y),
            width: Double(max(1, frame.picturePx.z)),
            height: Double(max(1, frame.picturePx.w)),
            znear: 0, zfar: 1
        )

        if var bd = frame.backdrop {
            // ---------------- 2027 Hi-Res HDR + 4-Level Bloom + ACES Composite ----------------
            ensureHDRTargets(width: Int(picVP.width.rounded()), height: Int(picVP.height.rounded()))
            guard let scene = sceneTex, bloomTex.count == 4 else { return }
            let sceneVP = MTLViewport(originX: 0, originY: 0, width: Double(scene.width), height: Double(scene.height), znear: 0, zfar: 1)

            let sRP = MTLRenderPassDescriptor()
            sRP.colorAttachments[0].texture = scene
            sRP.colorAttachments[0].loadAction = .clear
            sRP.colorAttachments[0].storeAction = .store
            sRP.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
            if let enc = cb.makeRenderCommandEncoder(descriptor: sRP) {
                enc.setViewport(sceneVP)
                enc.setRenderPipelineState(backdropPSO)
                enc.setFragmentBytes(&bd, length: MemoryLayout<BackdropUniforms>.stride, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

                // Sculpted neon-bevel maze walls
                enc.setRenderPipelineState(mazeLayerPSO)
                enc.setFragmentTexture(frame.mazeFlashWhite ? mazeTexFlash : mazeTexNormal, index: 0)
                enc.setFragmentSamplerState(linearSampler, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

                encode(enc, pso: hdrSpritePSO, items: frame.world, xform: frame.worldXform, viewport: sceneVP, sampler: linearSampler)
                encode(enc, pso: hdrAdditivePSO, items: frame.worldAdditive, xform: frame.worldXform, viewport: sceneVP, sampler: linearSampler)
                enc.endEncoding()
            }

            let seen = frame.soft ? titleBlur.encode(scene, in: cb) : scene
            func fsPass(src: MTLTexture, blur: MTLTexture? = nil, dst: MTLTexture, pso: MTLRenderPipelineState, uniforms: inout CompositeUniforms?) {
                let rp = MTLRenderPassDescriptor()
                rp.colorAttachments[0].texture = dst
                rp.colorAttachments[0].loadAction = .dontCare
                rp.colorAttachments[0].storeAction = .store
                guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
                enc.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(dst.width), height: Double(dst.height), znear: 0, zfar: 1))
                enc.setRenderPipelineState(pso)
                enc.setFragmentTexture(src, index: 0)
                if let b = blur { enc.setFragmentTexture(b, index: 1) }
                enc.setFragmentSamplerState(linearSampler, index: 0)
                if var u = uniforms { enc.setFragmentBytes(&u, length: MemoryLayout<CompositeUniforms>.stride, index: 0) }
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                enc.endEncoding()
            }

            var compOpt: CompositeUniforms? = frame.composite
            var noU: CompositeUniforms? = nil
            fsPass(src: scene, dst: bloomTex[0], pso: prefilterPSO, uniforms: &compOpt)
            fsPass(src: bloomTex[0], dst: bloomTex[1], pso: downPSO, uniforms: &noU)
            fsPass(src: bloomTex[1], dst: bloomTex[2], pso: downPSO, uniforms: &noU)
            fsPass(src: bloomTex[2], dst: bloomTex[3], pso: downPSO, uniforms: &noU)
            fsPass(src: bloomTex[2], blur: bloomTex[3], dst: bloomTex[2], pso: upPSO, uniforms: &noU)
            fsPass(src: bloomTex[1], blur: bloomTex[2], dst: bloomTex[1], pso: upPSO, uniforms: &noU)
            fsPass(src: bloomTex[0], blur: bloomTex[1], dst: bloomTex[0], pso: upPSO, uniforms: &noU)

            // Final composite + HUD + BBC frame overlay
            let outRP = MTLRenderPassDescriptor()
            outRP.colorAttachments[0].texture = target
            outRP.colorAttachments[0].loadAction = .clear
            outRP.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
            outRP.colorAttachments[0].storeAction = .store
            if let enc = cb.makeRenderCommandEncoder(descriptor: outRP) {
                enc.setViewport(picVP)
                enc.setRenderPipelineState(compositePSO)
                enc.setFragmentTexture(seen, index: 0)
                enc.setFragmentTexture(bloomTex[0], index: 1)
                enc.setFragmentSamplerState(linearSampler, index: 0)
                var comp = frame.composite
                enc.setFragmentBytes(&comp, length: MemoryLayout<CompositeUniforms>.stride, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

                encode(enc, pso: outputSpritePSO, items: frame.hud, xform: frame.hudXform, viewport: picVP, sampler: linearSampler)
                encode(enc, pso: outputSpritePSO, items: frame.overlay, xform: frame.overlayXform, viewport: fullVP, sampler: linearSampler)
                enc.endEncoding()
            }
        } else {
            // ---------------- Authentic 1982 BBC Micro MODE 2 ----------------
            if frame.showPlayfield {
                playfieldTex.replace(
                    region: MTLRegionMake2D(0, 0, MazeCanvas.width, MazeCanvas.height),
                    mipmapLevel: 0,
                    withBytes: frame.playfieldRGBA,
                    bytesPerRow: MazeCanvas.width * 4
                )
            }
            let outRP = MTLRenderPassDescriptor()
            outRP.colorAttachments[0].texture = target
            outRP.colorAttachments[0].loadAction = .clear
            outRP.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
            outRP.colorAttachments[0].storeAction = .store
            if let enc = cb.makeRenderCommandEncoder(descriptor: outRP) {
                if frame.showPlayfield {
                    enc.setViewport(picVP)
                    enc.setRenderPipelineState(playfieldPSO)
                    enc.setFragmentTexture(playfieldTex, index: 0)
                    enc.setFragmentSamplerState(nearestSampler, index: 0)
                    enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                }
                encode(enc, pso: outputSpritePSO, items: frame.overlay, xform: frame.overlayXform, viewport: fullVP, sampler: linearSampler)
                enc.endEncoding()
            }
        }
    }
}
