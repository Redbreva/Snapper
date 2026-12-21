import AVFoundation
import Foundation
import SnapperCore

/// Lock-free BBC Micro SN76489 audio synthesizer matching Acornsoft Snapper V1:
/// - Channel 0: LFSR noise pip for eating pellets
/// - Channel 1 & 3: 43-note 2-voice READY! fanfare (`f = 261.6256 * 2^((p - 53) / 48)`)
/// - Channel 2: Rising ENVELOPE 1 energizer hum
/// - Channel 1: ENVELOPE 2 fruit/ghost-eat arpeggio sweep + 5-stage death sweep
final class AudioEngine: @unchecked Sendable {
    var enabled: Bool = true {
        didSet {
            lock.lock()
            enabledFlag = enabled
            if !enabled {
                pendingEvents.append(.silenceAll)
            }
            lock.unlock()
        }
    }

    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let sampleRate: Double = 44_100
    private let lock = NSLock()
    private var pendingEvents: [SoundEvent] = []
    private var enabledFlag = true

    // Audio-thread-only voices
    private struct SquareVoice {
        var freq: Double = 0
        var endFreq: Double = 0
        var amp: Double = 0
        var phase: Double = 0
        var age: Double = 0
        var dur: Double = 0
    }

    private var ch1 = SquareVoice()
    private var ch2 = SquareVoice() // energizer hum
    private var ch3 = SquareVoice() // READY harmony

    private var noiseAmp: Double = 0
    private var noiseTimeLeft: Double = 0
    private var noiseClock: Double = 0
    private var lfsr: UInt16 = 0xACE1
    private var noiseOut: Float = 0

    // READY tune sequencer
    private var tuneActive = false
    private var tuneIndex = 0
    private var tuneTimeLeft: Double = 0

    init() {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        let node = AVAudioSourceNode { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            self.render(frameCount: Int(frameCount), bufferList: audioBufferList)
            return noErr
        }
        self.sourceNode = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.42
        try? engine.start()
    }

    func enqueue(_ events: [SoundEvent]) {
        guard !events.isEmpty else { return }
        lock.lock()
        pendingEvents.append(contentsOf: events)
        lock.unlock()
    }

    private static func bbcPitchToHz(_ pitch: Int) -> Double {
        261.6256 * pow(2.0, Double(pitch - 53) / 48.0)
    }

    private func render(frameCount: Int, bufferList: UnsafeMutablePointer<AudioBufferList>) {
        let abl = UnsafeMutableAudioBufferListPointer(bufferList)
        guard let outL = abl[0].mData?.assumingMemoryBound(to: Float.self),
              let outR = abl.count > 1 ? abl[1].mData?.assumingMemoryBound(to: Float.self) : nil else { return }

        lock.lock()
        let events = pendingEvents
        pendingEvents.removeAll(keepingCapacity: true)
        let isEnabled = enabledFlag
        lock.unlock()

        for ev in events {
            switch ev {
            case .silenceAll:
                ch1.dur = 0; ch2.dur = 0; ch3.dur = 0
                noiseTimeLeft = 0
                tuneActive = false
            case .silenceEnergizer:
                ch2.dur = 0
            case .readyTune:
                guard isEnabled else { continue }
                tuneActive = true
                tuneIndex = 0
                tuneTimeLeft = 0
            case .pellet:
                guard isEnabled else { continue }
                noiseAmp = 0.22
                noiseTimeLeft = 0.045
            case .energizerHum(let pitch):
                guard isEnabled else { continue }
                let f0 = Self.bbcPitchToHz(Int(pitch))
                ch2 = SquareVoice(freq: f0, endFreq: f0 * 1.18, amp: 0.14, phase: ch2.phase, age: 0, dur: 0.24)
            case .fruitEat:
                guard isEnabled else { continue }
                ch1 = SquareVoice(freq: Self.bbcPitchToHz(0x30), endFreq: Self.bbcPitchToHz(0x60), amp: 0.22, phase: 0, age: 0, dur: 0.22)
            case .ghostEat:
                guard isEnabled else { continue }
                ch1 = SquareVoice(freq: Self.bbcPitchToHz(0x48), endFreq: Self.bbcPitchToHz(0x88), amp: 0.26, phase: 0, age: 0, dur: 0.30)
            case .deathSweep(let stage):
                guard isEnabled else { continue }
                let basePitch = max(16, 120 - stage * 18)
                let f0 = Self.bbcPitchToHz(basePitch * 2)
                let f1 = Self.bbcPitchToHz(max(12, basePitch - 14) * 2)
                ch1 = SquareVoice(freq: f0, endFreq: f1, amp: 0.24, phase: ch1.phase, age: 0, dur: 0.19)
            }
        }

        let dt = 1.0 / sampleRate
        for i in 0..<frameCount {
            if !isEnabled {
                outL[i] = 0
                outR[i] = 0
                continue
            }

            // READY tune sequencer (43 notes from AcornSoftSnapperV1.asm)
            if tuneActive {
                tuneTimeLeft -= dt
                if tuneTimeLeft <= 0 {
                    if tuneIndex >= SnapperAssets.readyTuneNotes.count {
                        tuneActive = false
                    } else {
                        let entry = Int(SnapperAssets.readyTuneNotes[tuneIndex])
                        tuneIndex += 1
                        let isRest = (entry & 0x01) != 0
                        let durUnits = (entry & 0x02) != 0 ? 2 : 1
                        let durSec = Double(durUnits) * 0.068
                        let pitch = entry & 0xFC
                        tuneTimeLeft = durSec
                        if !isRest {
                            let f1 = Self.bbcPitchToHz(pitch)
                            let f3 = Self.bbcPitchToHz(max(4, pitch - 0x30))
                            ch1 = SquareVoice(freq: f1, endFreq: f1, amp: 0.18, phase: ch1.phase, age: 0, dur: durSec * 0.92)
                            ch3 = SquareVoice(freq: f3, endFreq: f3, amp: 0.12, phase: ch3.phase, age: 0, dur: durSec * 0.92)
                        }
                    }
                }
            }

            var s: Float = 0

            func sampleSquare(_ v: inout SquareVoice) -> Float {
                guard v.dur > 0 && v.age < v.dur else { return 0 }
                let t = v.age / v.dur
                let freq = v.freq + (v.endFreq - v.freq) * t
                v.phase += freq * dt
                if v.phase >= 1 { v.phase -= 1 }
                v.age += dt
                let env = Float(1.0 - t * 0.35)
                return (v.phase < 0.5 ? 1 : -1) * Float(v.amp) * env
            }

            s += sampleSquare(&ch1)
            s += sampleSquare(&ch2)
            s += sampleSquare(&ch3)

            if noiseTimeLeft > 0 {
                noiseTimeLeft -= dt
                noiseClock += 1800.0 * dt
                if noiseClock >= 1.0 {
                    noiseClock -= 1.0
                    let bit = ((lfsr >> 0) ^ (lfsr >> 2) ^ (lfsr >> 3) ^ (lfsr >> 5)) & 1
                    lfsr = (lfsr >> 1) | (bit << 15)
                    noiseOut = (lfsr & 1) == 0 ? 1 : -1
                }
                s += noiseOut * Float(noiseAmp * (noiseTimeLeft / 0.045))
            }

            let clamped = max(-0.85, min(0.85, s))
            outL[i] = clamped
            outR[i] = clamped
        }
    }
}
