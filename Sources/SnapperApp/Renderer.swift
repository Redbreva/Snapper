import Metal
import MetalKit
import simd
import SnapperCore

final class FrameData {
    var playfieldRGBA = [UInt8](repeating: 0, count: MazeCanvas.width * MazeCanvas.height * 4)
    var showPlayfield = false
    var overlay: [SpriteInstance] = []
    var overlayXform = SIMD4<Float>(0, 0, 1.0 / 1024.0, 1.0 / 832.0)
    var picturePx = SIMD4<Float>(0, 0, 1024, 768)

    func reset() {
        overlay.removeAll(keepingCapacity: true)
        showPlayfield = false
    }
}

final class Renderer {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let atlas: Atlas
    let outputFormat: MTLPixelFormat = .bgra8Unorm_srgb

    private let playfieldTex: MTLTexture
    private let playfieldPSO: MTLRenderPipelineState
    private let spritePSO: MTLRenderPipelineState
    private let nearestSampler: MTLSamplerState
    private let linearSampler: MTLSamplerState
    private let maxInstances = 16_000
    private var buffers: [MTLBuffer] = []
    private var bufferIdx = 0
    private let frameSemaphore = DispatchSemaphore(value: 3)

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct SpriteInst {
        float4 posSize; // center.xy, size.xy
        float4 uv;      // u0, v0, u1, v1
        float4 color;   // premultiplied linear RGBA
    };

    struct VOut {
        float4 pos [[position]];
        float2 uv;
        float4 col;
    };

    vertex VOut playfieldVS(uint vid [[vertex_id]]) {
        float2 p[4] = { {-1, -1}, {1, -1}, {-1, 1}, {1, 1} };
        float2 t[4] = { {0, 1}, {1, 1}, {0, 0}, {1, 0} };
        VOut o;
        o.pos = float4(p[vid], 0, 1);
        o.uv = t[vid];
        o.col = float4(1);
        return o;
    }

    fragment float4 playfieldFS(VOut in [[stage_in]], texture2d<float> tex [[texture(0)]], sampler samp [[sampler(0)]]) {
        return tex.sample(samp, in.uv);
    }

    vertex VOut spriteVS(uint vid [[vertex_id]], uint iid [[instance_id]],
                         const device SpriteInst* inst [[buffer(0)]],
                         constant float4& xform [[buffer(1)]]) {
        float2 corner[4] = { {-0.5, -0.5}, {0.5, -0.5}, {-0.5, 0.5}, {0.5, 0.5} };
        float2 tc[4]     = { {0, 0}, {1, 0}, {0, 1}, {1, 1} };
        SpriteInst s = inst[iid];
        float2 p = s.posSize.xy + corner[vid] * s.posSize.zw;
        float2 ndc = (p - xform.xy) * xform.zw * 2.0 - 1.0;
        VOut o;
        o.pos = float4(ndc, 0, 1);
        o.uv = float2(mix(s.uv.x, s.uv.z, tc[vid].x), mix(s.uv.y, s.uv.w, tc[vid].y));
        o.col = s.color;
        return o;
    }

    fragment float4 spriteFS(VOut in [[stage_in]], texture2d<float> tex [[texture(0)]], sampler samp [[sampler(0)]]) {
        float4 t = tex.sample(samp, in.uv);
        return t * in.col;
    }
    """

    init?(device: MTLDevice) {
        self.device = device
        guard let queue = device.makeCommandQueue(),
              let atlas = Atlas(device: device),
              let lib = try? device.makeLibrary(source: Self.shaderSource, options: nil) else {
            return nil
        }
        self.queue = queue
        self.atlas = atlas

        // Playfield 160x256 texture (authentic BBC Micro MODE 2)
        let pDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm_srgb,
            width: MazeCanvas.width,
            height: MazeCanvas.height,
            mipmapped: false
        )
        pDesc.usage = [.shaderRead]
        guard let pTex = device.makeTexture(descriptor: pDesc) else { return nil }
        self.playfieldTex = pTex

        // Playfield pipeline
        let pfDesc = MTLRenderPipelineDescriptor()
        pfDesc.vertexFunction = lib.makeFunction(name: "playfieldVS")
        pfDesc.fragmentFunction = lib.makeFunction(name: "playfieldFS")
        pfDesc.colorAttachments[0].pixelFormat = outputFormat
        guard let pfPSO = try? device.makeRenderPipelineState(descriptor: pfDesc) else { return nil }
        self.playfieldPSO = pfPSO

        // Premultiplied alpha sprite pipeline
        let spDesc = MTLRenderPipelineDescriptor()
        spDesc.vertexFunction = lib.makeFunction(name: "spriteVS")
        spDesc.fragmentFunction = lib.makeFunction(name: "spriteFS")
        let att = spDesc.colorAttachments[0]!
        att.pixelFormat = outputFormat
        att.isBlendingEnabled = true
        att.rgbBlendOperation = .add
        att.alphaBlendOperation = .add
        att.sourceRGBBlendFactor = .one
        att.destinationRGBBlendFactor = .oneMinusSourceAlpha
        att.sourceAlphaBlendFactor = .one
        att.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        guard let spPSO = try? device.makeRenderPipelineState(descriptor: spDesc) else { return nil }
        self.spritePSO = spPSO

        let nDesc = MTLSamplerDescriptor()
        nDesc.minFilter = .nearest
        nDesc.magFilter = .nearest
        nDesc.sAddressMode = .clampToEdge
        nDesc.tAddressMode = .clampToEdge
        self.nearestSampler = device.makeSamplerState(descriptor: nDesc)!

        let lDesc = MTLSamplerDescriptor()
        lDesc.minFilter = .linear
        lDesc.magFilter = .linear
        lDesc.sAddressMode = .clampToEdge
        lDesc.tAddressMode = .clampToEdge
        self.linearSampler = device.makeSamplerState(descriptor: lDesc)!

        for _ in 0..<3 {
            guard let buf = device.makeBuffer(length: maxInstances * MemoryLayout<SpriteInstance>.stride, options: .storageModeShared) else { return nil }
            buffers.append(buf)
        }
    }

    func render(frame: FrameData, to target: MTLTexture, commandBuffer cb: MTLCommandBuffer) {
        frameSemaphore.wait()
        cb.addCompletedHandler { [weak self] _ in
            self?.frameSemaphore.signal()
        }

        if frame.showPlayfield {
            playfieldTex.replace(
                region: MTLRegionMake2D(0, 0, MazeCanvas.width, MazeCanvas.height),
                mipmapLevel: 0,
                withBytes: frame.playfieldRGBA,
                bytesPerRow: MazeCanvas.width * 4
            )
        }

        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = target
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        rp.colorAttachments[0].storeAction = .store

        guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return }

        // 1. Draw crisp nearest-neighbor MODE 2 playfield in BBC picture region
        if frame.showPlayfield {
            let vpX = Double(frame.picturePx.x)
            let vpY = Double(frame.picturePx.y)
            let vpW = Double(frame.picturePx.z)
            let vpH = Double(frame.picturePx.w)
            // Keep exact 4:3 BBC Micro display aspect centered inside picturePx
            enc.setViewport(MTLViewport(originX: vpX, originY: vpY, width: vpW, height: vpH, znear: 0, zfar: 1))
            enc.setRenderPipelineState(playfieldPSO)
            enc.setFragmentTexture(playfieldTex, index: 0)
            enc.setFragmentSamplerState(nearestSampler, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }

        // 2. Draw full-window overlay (HUD popups, title, scores, BBCFrame key strip, banners)
        enc.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(target.width), height: Double(target.height), znear: 0, zfar: 1))
        let count = min(frame.overlay.count, maxInstances)
        if count > 0 {
            let buf = buffers[bufferIdx]
            bufferIdx = (bufferIdx + 1) % buffers.count
            frame.overlay.withUnsafeBytes { raw in
                buf.contents().copyMemory(from: raw.baseAddress!, byteCount: count * MemoryLayout<SpriteInstance>.stride)
            }
            var xf = frame.overlayXform
            enc.setRenderPipelineState(spritePSO)
            enc.setVertexBuffer(buf, offset: 0, index: 0)
            enc.setVertexBytes(&xf, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            enc.setFragmentTexture(atlas.texture, index: 0)
            enc.setFragmentSamplerState(linearSampler, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }

        enc.endEncoding()
    }
}
