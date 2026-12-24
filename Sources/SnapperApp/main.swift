import AppKit
import BBCAppShell
import BBCFrame
import CoreGraphics
import Foundation
import ImageIO
import Metal
import MetalKit
import SnapperCore
import UniformTypeIdentifiers

enum SnapshotRunner {
    static func run(outputDir: URL) {
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        guard let device = MTLCreateSystemDefaultDevice(),
              let renderer = Renderer(device: device) else {
            fputs("SnapshotRunner: Metal unavailable\n", stderr)
            exit(1)
        }

        let w = 2048, h = 1664
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: renderer.outputFormat, width: w, height: h, mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        guard let target = device.makeTexture(descriptor: desc) else { exit(1) }

        let viewSize = FrameLayout.logical
        let layout = FrameLayout.fit(viewSize)
        let input = InputManager()
        let audio = AudioEngine()
        audio.enabled = false
        audio.musicEnabled = false

        let shots: [(String, DisplayMode, (GameScene) -> Void)] = [
            ("00_title.png", .modern, { _ in }),
            ("06_title_bbc.png", .micro, { _ in }),
            ("07_briefing.png", .modern, { $0.showBriefing = true }),
            ("01_gameplay_hires.png", .modern, { sc in
                sc.game.startNewGame()
                sc.game._setStateForTesting(
                    mode: .playing,
                    player: PlayerActor(x: 30, y: 17, dx: 1, dy: 0, facing: 3, animPhase: 0),
                    ghosts: [
                        GhostActor(slot: 0, x: 45, y: 40, dx: 1, dy: 0, facing: 1, state: .normal, colourMask: 0xFF),
                        GhostActor(slot: 1, x: 39, y: 31, dx: 0, dy: 1, facing: 2, state: .normal, colourMask: 0x33),
                        GhostActor(slot: 2, x: 24, y: 32, dx: -1, dy: 0, facing: 0, state: .normal, colourMask: 0xFC),
                        GhostActor(slot: 3, x: 54, y: 17, dx: -1, dy: 0, facing: 0, state: .normal, colourMask: 0x03),
                    ],
                    score: 1420,
                    level: 0,
                    spareLives: 2,
                    fruit: FruitState(active: true, spriteID: 0x0F, timer: 500)
                )
                sc.animTime = 0.08
            }),
            ("02_energized_hires.png", .modern, { sc in
                sc.game.startNewGame()
                sc.game._setStateForTesting(
                    mode: .playing,
                    player: PlayerActor(x: 15, y: 52, dx: -1, dy: 0, facing: 0, animPhase: 1),
                    ghosts: [
                        GhostActor(slot: 0, x: 27, y: 52, dx: 1, dy: 0, facing: 1, state: .frightened, colourMask: 0xFF),
                        GhostActor(slot: 1, x: 39, y: 40, dx: 0, dy: 1, facing: 2, state: .frightened, colourMask: 0x33),
                        GhostActor(slot: 2, x: 54, y: 52, dx: -1, dy: 0, facing: 0, state: .eaten, routeDirection: 3, colourMask: 0xFC),
                        GhostActor(slot: 3, x: 51, y: 17, dx: 1, dy: 0, facing: 1, state: .frightened, colourMask: 0x03),
                    ],
                    score: 3650,
                    level: 1,
                    spareLives: 2,
                    energizerTimer: 120,
                    powerPelletFlags: 0xFD
                )
                sc.animTime = 0.08
                sc.vfx.spawnPowerPellet(x: 96, y: 696)
                sc.vfx.update(dt: 0.22)
            }),
            ("03_bbc_micro.png", .micro, { sc in
                sc.game.startNewGame()
                sc.game._setStateForTesting(
                    mode: .playing,
                    player: PlayerActor(x: 30, y: 17, dx: 1, dy: 0, facing: 3, animPhase: 0),
                    ghosts: [
                        GhostActor(slot: 0, x: 45, y: 40, dx: 1, dy: 0, facing: 1, state: .normal, colourMask: 0xFF),
                        GhostActor(slot: 1, x: 39, y: 31, dx: 0, dy: 1, facing: 2, state: .normal, colourMask: 0x33),
                        GhostActor(slot: 2, x: 24, y: 32, dx: -1, dy: 0, facing: 0, state: .normal, colourMask: 0xFC),
                        GhostActor(slot: 3, x: 54, y: 17, dx: -1, dy: 0, facing: 0, state: .normal, colourMask: 0x03),
                    ],
                    score: 1420,
                    level: 0,
                    spareLives: 2,
                    fruit: FruitState(active: true, spriteID: 0x0F, timer: 500)
                )
                sc.animTime = 0.08
            }),
            ("04_high_scores.png", .modern, { sc in
                sc.game.showHighScores()
            }),
            ("05_controls.png", .modern, { sc in
                sc.game.showControls()
            }),
        ]

        let frame = FrameData()
        let tmpURL = outputDir.appendingPathComponent(".snap_hs.json")
        for (name, mode, setup) in shots {
            try? FileManager.default.removeItem(at: tmpURL)
            let store = SnapperHighScoreStore(fileURL: tmpURL)
            if name == "04_high_scores.png" {
                store.insert(name: "Mark", score: 12450, level: 4)
                store.insert(name: "Acorn", score: 8600, level: 3)
            }
            let game = SnapperGame(highScores: store)
            let sc = GameScene(renderer: renderer, audio: audio, input: input, game: game)
            sc.displayMode = mode
            sc.hostViewSize = viewSize
            sc.stripRect = layout.strip
            setup(sc)
            sc.update(dt: 0.016, into: frame)
            frame.picturePx = layout.picturePixels(viewSize: viewSize, targetWidth: w, targetHeight: h)

            guard let cb = renderer.queue.makeCommandBuffer() else { exit(1) }
            renderer.render(frame: frame, to: target, commandBuffer: cb, useSemaphore: false)
            cb.commit()
            cb.waitUntilCompleted()

            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            target.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            let cs = CGColorSpaceCreateDeviceRGB()
            if let dp = CGDataProvider(data: Data(bytes) as CFData),
               let img = CGImage(
                   width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                   bytesPerRow: w * 4, space: cs,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                   provider: dp, decode: nil, shouldInterpolate: false, intent: .defaultIntent
               ) {
                let destURL = outputDir.appendingPathComponent(name)
                if let dest = CGImageDestinationCreateWithURL(destURL as CFURL, UTType.png.identifier as CFString, 1, nil) {
                    CGImageDestinationAddImage(dest, img, nil)
                    CGImageDestinationFinalize(dest)
                }
            }
        }
        try? FileManager.default.removeItem(at: tmpURL)
        print("Snapshots written to \(outputDir.path)")
    }
}

final class GameView: MTKView, MTKViewDelegate {
    let renderer: Renderer
    let scene: GameScene
    let input: InputManager
    private let frameData = FrameData()
    private var lastTime: CFTimeInterval = CACurrentMediaTime()
    private var layout = FrameLayout.fit(FrameLayout.logical)

    init(frame: NSRect, device: MTLDevice, renderer: Renderer, scene: GameScene, input: InputManager) {
        self.renderer = renderer
        self.scene = scene
        self.input = input
        super.init(frame: frame, device: device)
        self.colorPixelFormat = renderer.outputFormat
        self.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        self.preferredFramesPerSecond = 60
        self.delegate = self

        let tracking = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(tracking)
    }

    required init(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { true }

    override func keyDown(with event: NSEvent) {
        input.keyDown(event.keyCode, characters: event.characters)
    }

    override func keyUp(with event: NSEvent) {
        input.keyUp(event.keyCode)
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        scene.stripHover = KeyStrip.hit(layout.strip, p)
    }

    override func mouseExited(with event: NSEvent) {
        scene.stripHover = nil
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let f = KeyStrip.fKeyNumber(at: p, in: layout.strip) {
            scene.pressKey(f)
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let dt = min(0.05, max(0.0, now - lastTime))
        lastTime = now

        layout = FrameLayout.fit(bounds.size)
        scene.hostViewSize = bounds.size
        scene.stripRect = layout.strip
        scene.update(dt: dt, into: frameData)

        guard let drawable = currentDrawable,
              let cb = renderer.queue.makeCommandBuffer() else { return }
        frameData.picturePx = layout.picturePixels(
            viewSize: bounds.size,
            targetWidth: drawable.texture.width,
            targetHeight: drawable.texture.height
        )
        renderer.render(frame: frameData, to: drawable.texture, commandBuffer: cb)
        cb.present(drawable)
        cb.commit()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, GameSceneHost {
    var window: NSWindow!
    var scene: GameScene?
    var input: InputManager?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let renderer = Renderer(device: device) else {
            let alert = NSAlert()
            alert.messageText = "Metal is required to run Snapper."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }

        let input = InputManager()
        let audio = AudioEngine()
        let scene = GameScene(renderer: renderer, audio: audio, input: input)
        scene.host = self
        self.input = input
        self.scene = scene

        window = BBCAppShell.makeWindow(BBCWindowConfig(title: "Snapper"))
        window.acceptsMouseMovedEvents = true
        let rect = window.contentRect(forFrameRect: window.frame)

        let view = GameView(frame: rect, device: device, renderer: renderer, scene: scene, input: input)
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        NSApp.activate(ignoringOtherApps: true)
        buildMenu()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillResignActive(_ notification: Notification) {
        input?.clearAll()
        scene?.pauseIfPlaying()
    }

    func toggleFullScreen() {
        window?.toggleFullScreen(nil)
    }

    private func buildMenu() {
        BBCAppShell.installStandardMenu(BBCMenuConfig(
            appName: "Snapper",
            onPauseResume: { [weak self] in self?.scene?.pressKey(2) },
            onEndGame: { [weak self] in self?.scene?.pressKey(11) },
            onToggleDisplayMode: { [weak self] in self?.scene?.pressKey(12) },
            onToggleFullScreen: { [weak self] in self?.toggleFullScreen() }
        ))
    }
}

if BBCAppShell.handleStandardCLI(
    onIcon: { IconRenderer.render(to: $0) },
    onSnapshot: { SnapshotRunner.run(outputDir: $0) }
) {
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
