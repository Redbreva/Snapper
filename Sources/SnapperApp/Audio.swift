import AVFoundation
import Foundation
import SnapperCore

/// Dual-mode lock-free stereo audio engine:
/// - **BBC Micro mode (`hiResMode == false`):** authentic 1982 SN76489 square-wave & LFSR noise SFX (no music).
/// - **2027 Hi-Res mode (`hiResMode == true`):** ZERO square waves — lush stereo procedural arcade synthwave
///   soundtrack (`F4` toggle: filtered triangle bass, detuned warm pad chords, playful bell arpeggio, stereo ping-pong
///   delay) + stereo-panned marimba/crystal/brass Foley SFX.
final class AudioEngine: @unchecked Sendable {
    struct QueuedEvent {
        let event: SoundEvent
        let pan: Float // -1 left .. +1 right
    }

    var enabled: Bool = true {
        didSet {
            lock.lock()
            enabledFlag = enabled
            if !enabled { pendingEvents.append(QueuedEvent(event: .silenceAll, pan: 0)) }
            lock.unlock()
        }
    }

    var musicEnabled: Bool = true {
        didSet {
            lock.lock()
            musicFlag = musicEnabled
            lock.unlock()
        }
    }

    var hiResMode: Bool = true {
        didSet {
            lock.lock()
            hiResFlag = hiResMode
            lock.unlock()
        }
    }

    /// 1 = playing, 2 = energized, 3 = no music: off the board, and while the fanfare plays
    var musicState: Int = 3 {
        didSet {
            lock.lock()
            stateFlag = musicState
            lock.unlock()
        }
    }

    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let sampleRate: Double = 44_100
    private let lock = NSLock()
    private var pendingEvents: [QueuedEvent] = []
    private var enabledFlag = true
    private var musicFlag = true
    private var hiResFlag = true
    private var stateFlag = 3

    // BBC SN76489 chip voices (audio-thread-only)
    private struct SquareVoice {
        var freq: Double = 0
        var endFreq: Double = 0
        var amp: Double = 0
        var phase: Double = 0
        var age: Double = 0
        var dur: Double = 0
    }
    private var ch1 = SquareVoice()
    private var ch2 = SquareVoice()
    private var ch3 = SquareVoice()
    private var noiseAmp: Double = 0
    private var noiseTimeLeft: Double = 0
    private var noiseClock: Double = 0
    private var lfsr: UInt16 = 0xACE1
    private var noiseOut: Float = 0

    // Hi-Res synth Foley voices (ZERO square waves: pure sine / triangle / FM bell)
    private struct SynthVoice {
        var freq: Double = 0
        var endFreq: Double = 0
        var amp: Double = 0
        var age: Double = 0
        var dur: Double = 0
        var phase: Double = 0
        var modPhase: Double = 0
        var pan: Float = 0
        var isBell: Bool = false
        /// A fanfare note, at full strength for its whole length as the BBC's are, rather than dying away.
        var isHeld: Bool = false
    }
    private var synthVoices: [SynthVoice] = []
    private var pelletToggle = false
    private var hrEnergizerActive = false
    private var hrEnergizerFreq: Double = 180
    private var hrEnergizerPhase: Double = 0
    private var hrEnergizerTime: Double = 0

    // Shared READY tune sequencer
    private var tuneActive = false
    private var tuneIndex = 0
    private var tuneTimeLeft: Double = 0

    // Hi-Res procedural arcade synthwave music
    private var songTime: Double = 0
    private var songFade: Float = 0
    private var bassPhase: Double = 0
    private var bassLP: Float = 0
    private var arpPhase: Double = 0
    private var padPhases = [Double](repeating: 0, count: 6)
    private var delayBufL = [Float](repeating: 0, count: 16_384)
    private var delayBufR = [Float](repeating: 0, count: 16_384)
    private var delayIdx = 0

    init() {
        synthVoices.reserveCapacity(24)
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        let node = AVAudioSourceNode { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            self.render(frameCount: Int(frameCount), bufferList: audioBufferList)
            return noErr
        }
        self.sourceNode = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.44
        try? engine.start()
    }

    func enqueue(_ events: [SoundEvent], pan: Float = 0) {
        guard !events.isEmpty else { return }
        lock.lock()
        for e in events {
            pendingEvents.append(QueuedEvent(event: e, pan: max(-1, min(1, pan))))
        }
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
        let sfxOn = enabledFlag
        let musOn = musicFlag
        let isHiRes = hiResFlag
        let mState = stateFlag
        lock.unlock()

        for qe in events {
            let ev = qe.event
            let pan = qe.pan
            switch ev {
            case .silenceAll:
                ch1.dur = 0; ch2.dur = 0; ch3.dur = 0
                noiseTimeLeft = 0
                tuneActive = false
                hrEnergizerActive = false
                synthVoices.removeAll(keepingCapacity: true)
            case .silenceEnergizer:
                ch2.dur = 0
                hrEnergizerActive = false
            case .readyTune:
                guard sfxOn else { continue }
                tuneActive = true
                tuneIndex = 0
                tuneTimeLeft = 0
                songTime = 0   // the music starts from its first bar when play does
            case .pellet:
                guard sfxOn else { continue }
                if isHiRes {
                    pelletToggle.toggle()
                    let f = pelletToggle ? 523.25 : 440.0
                    synthVoices.append(SynthVoice(freq: f, endFreq: f * 1.12, amp: 0.14, age: 0, dur: 0.085, phase: 0, modPhase: 0, pan: pan, isBell: true))
                } else {
                    noiseAmp = 0.22
                    noiseTimeLeft = 0.045
                }
            case .energizerHum(let pitch):
                guard sfxOn else { continue }
                let f0 = Self.bbcPitchToHz(Int(pitch))
                if isHiRes {
                    hrEnergizerActive = true
                    hrEnergizerFreq = max(140, min(620, f0 * 0.55))
                    hrEnergizerTime = 0.30
                } else {
                    ch2 = SquareVoice(freq: f0, endFreq: f0 * 1.18, amp: 0.14, phase: ch2.phase, age: 0, dur: 0.24)
                }
            case .fruitEat:
                guard sfxOn else { continue }
                if isHiRes {
                    for (idx, n) in [523.25, 659.25, 783.99, 1046.5].enumerated() {
                        synthVoices.append(SynthVoice(freq: n, endFreq: n * 1.02, amp: 0.16, age: -Double(idx) * 0.04, dur: 0.18, phase: 0, modPhase: 0, pan: pan, isBell: true))
                    }
                } else {
                    ch1 = SquareVoice(freq: Self.bbcPitchToHz(0x30), endFreq: Self.bbcPitchToHz(0x60), amp: 0.22, phase: 0, age: 0, dur: 0.22)
                }
            case .ghostEat:
                guard sfxOn else { continue }
                if isHiRes {
                    synthVoices.append(SynthVoice(freq: 220, endFreq: 880, amp: 0.22, age: 0, dur: 0.28, phase: 0, modPhase: 0, pan: pan, isBell: false))
                    synthVoices.append(SynthVoice(freq: 440, endFreq: 1320, amp: 0.14, age: 0.03, dur: 0.26, phase: 0, modPhase: 0, pan: -pan * 0.4, isBell: true))
                } else {
                    ch1 = SquareVoice(freq: Self.bbcPitchToHz(0x48), endFreq: Self.bbcPitchToHz(0x88), amp: 0.26, phase: 0, age: 0, dur: 0.30)
                }
            case .deathSweep(let stage):
                guard sfxOn else { continue }
                let basePitch = max(16, 120 - stage * 18)
                let f0 = Self.bbcPitchToHz(basePitch * 2)
                let f1 = Self.bbcPitchToHz(max(12, basePitch - 14) * 2)
                if isHiRes {
                    synthVoices.append(SynthVoice(freq: f0 * 0.65, endFreq: f1 * 0.55, amp: 0.20, age: 0, dur: 0.22, phase: 0, modPhase: 0, pan: 0, isBell: false))
                } else {
                    ch1 = SquareVoice(freq: f0, endFreq: f1, amp: 0.24, phase: ch1.phase, age: 0, dur: 0.19)
                }
            }
        }

        let dt = 1.0 / sampleRate
        let twoPi = 2.0 * Double.pi
        // Subtle neon-funk synthwave chord progression (Am - F - C - G)
        let bassNotes: [Double] = [55.0, 43.65, 65.41, 49.0]
        let padChords: [[Double]] = [
            [220.0, 261.63, 329.63],
            [174.61, 220.0, 261.63],
            [196.0, 261.63, 329.63],
            [196.0, 246.94, 293.66],
        ]
        let arpOffsets: [Double] = [1.0, 1.5, 2.0, 1.5, 1.2, 1.5, 2.0, 2.4]

        for i in 0..<frameCount {
            var L: Float = 0
            var R: Float = 0

            // READY! 43-note fanfare
            if tuneActive && sfxOn {
                tuneTimeLeft -= dt
                if tuneTimeLeft <= 0 {
                    if tuneIndex >= SnapperAssets.readyTuneNotes.count {
                        tuneActive = false
                    } else {
                        let entry = Int(SnapperAssets.readyTuneNotes[tuneIndex])
                        tuneIndex += 1
                        let isRest = (entry & 0x01) != 0
                        let durUnits = (entry & 0x02) != 0 ? 2 : 1
                        let durSec = Double(durUnits) * SnapperAssets.readyTuneUnit
                        let pitch = entry & 0xFC
                        tuneTimeLeft = durSec
                        if !isRest {
                            let f1 = Self.bbcPitchToHz(pitch)
                            let f3 = Self.bbcPitchToHz(max(4, pitch - 0x30))
                            if isHiRes {
                                synthVoices.append(SynthVoice(freq: f1, endFreq: f1, amp: 0.30, age: 0, dur: durSec * 0.92, phase: 0, modPhase: 0, pan: 0.25, isBell: true, isHeld: true))
                                synthVoices.append(SynthVoice(freq: f3, endFreq: f3, amp: 0.21, age: 0, dur: durSec * 0.92, phase: 0, modPhase: 0, pan: -0.25, isBell: false, isHeld: true))
                            } else {
                                ch1 = SquareVoice(freq: f1, endFreq: f1, amp: 0.18, phase: ch1.phase, age: 0, dur: durSec * 0.92)
                                ch3 = SquareVoice(freq: f3, endFreq: f3, amp: 0.12, phase: ch3.phase, age: 0, dur: durSec * 0.92)
                            }
                        }
                    }
                }
            }

            if isHiRes {
                // 1. Procedural arcade synthwave soundtrack (F4 toggle, zero square waves)
                songFade += ((musOn && mState != 3 ? 1 : 0) - songFade) * 0.0006
                if songFade > 0.001 {
                    let bpm: Double = (mState == 2) ? 132.0 : 116.0
                    let beatLen = 60.0 / bpm
                    songTime += dt
                    let beat = songTime / beatLen
                    let bar = Int(beat / 4.0) % 4
                    let stepInBar = Int(beat * 2.0) % 8
                    let stepFrac = (beat * 2.0).truncatingRemainder(dividingBy: 1.0)

                    let musicGain: Float = 0.19 * songFade

                    // Warm filtered triangle bass
                    let bFreq = bassNotes[bar] * (stepInBar % 2 == 1 ? 2.0 : 1.0)
                    bassPhase += bFreq * dt
                    if bassPhase >= 1 { bassPhase -= 1 }
                    let tri = Float(4.0 * abs(bassPhase - 0.5) - 1.0)
                    let bEnv = Float(exp(-stepFrac * 3.8))
                    bassLP += (tri * bEnv - bassLP) * 0.08
                    let bOut = bassLP * musicGain * 0.85
                    L += bOut; R += bOut

                    // Lush detuned sine pad chord
                    var padSum: Float = 0
                    for (k, cf) in padChords[bar].enumerated() {
                        let p1 = k * 2
                        let p2 = k * 2 + 1
                        padPhases[p1] += cf * 0.996 * dt
                        padPhases[p2] += cf * 1.004 * dt
                        padSum += Float(sin(padPhases[p1] * twoPi) + sin(padPhases[p2] * twoPi)) * 0.12
                    }
                    let padLevel = padSum * musicGain * (mState == 2 ? 0.52 : 0.38)
                    L += padLevel * 0.9; R += padLevel * 1.1

                    // Playful marimba/bell arpeggio (gentle stereo delay)
                    let aFreq = padChords[bar][0] * arpOffsets[stepInBar] * (mState == 2 ? 1.5 : 1.0)
                    arpPhase += aFreq * dt
                    if arpPhase >= 1 { arpPhase -= 1 }
                    let aEnv = Float(exp(-stepFrac * 6.5))
                    let arpSig = Float(sin(arpPhase * twoPi) * 0.8 + sin(arpPhase * twoPi * 2.0) * 0.2 * exp(-stepFrac * 12.0)) * aEnv * musicGain * 0.42

                    let dTapL = delayBufR[(delayIdx - 11025 + delayBufR.count) % delayBufR.count] * 0.36
                    let dTapR = delayBufL[(delayIdx - 14700 + delayBufL.count) % delayBufL.count] * 0.36
                    delayBufL[delayIdx] = arpSig + dTapL
                    delayBufR[delayIdx] = arpSig * 0.4 + dTapR
                    delayIdx = (delayIdx + 1) % delayBufL.count
                    L += arpSig + dTapL
                    R += arpSig * 0.6 + dTapR
                }

                // 2. Smooth energizer pulse
                if hrEnergizerActive && sfxOn && hrEnergizerTime > 0 {
                    hrEnergizerTime -= dt
                    hrEnergizerPhase += hrEnergizerFreq * dt
                    if hrEnergizerPhase >= 1 { hrEnergizerPhase -= 1 }
                    let pulse = Float(sin(hrEnergizerPhase * twoPi) * 0.7 + sin(hrEnergizerPhase * twoPi * 2.0) * 0.3)
                    let env = Float(min(1.0, hrEnergizerTime / 0.08)) * 0.09
                    L += pulse * env
                    R += pulse * env
                }

                // 3. Stereo-panned Foley synth voices
                if !synthVoices.isEmpty {
                    var write = 0
                    for idx in 0..<synthVoices.count {
                        var v = synthVoices[idx]
                        v.age += dt
                        if v.age < 0 {
                            synthVoices[write] = v; write += 1; continue
                        }
                        if v.age >= v.dur { continue }
                        let t = v.age / v.dur
                        let f = v.freq + (v.endFreq - v.freq) * t
                        v.phase += f * dt
                        v.modPhase += f * 2.0 * dt
                        let env = Float(v.isHeld ? min(1.0, v.age / 0.004, (v.dur - v.age) / 0.008) * (1.0 - t * 0.35)
                                                 : min(1.0, v.age / 0.008) * exp(-t * 3.8))
                        let sample: Float
                        if v.isBell {
                            let mod = sin(v.modPhase * twoPi) * 0.55 * (1.0 - t)
                            sample = Float(sin(v.phase * twoPi + mod)) * Float(v.amp) * env
                        } else {
                            let tri = 4.0 * abs(v.phase.truncatingRemainder(dividingBy: 1.0) - 0.5) - 1.0
                            sample = Float(sin(v.phase * twoPi) * 0.65 + tri * 0.35) * Float(v.amp) * env
                        }
                        let gL = (1.0 - v.pan) * 0.5 + 0.15
                        let gR = (1.0 + v.pan) * 0.5 + 0.15
                        L += sample * gL
                        R += sample * gR
                        synthVoices[write] = v
                        write += 1
                    }
                    synthVoices.removeSubrange(write..<synthVoices.count)
                }
            } else if sfxOn {
                // Authentic 1982 BBC Micro SN76489 square waves & LFSR noise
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
                var s: Float = sampleSquare(&ch1) + sampleSquare(&ch2) + sampleSquare(&ch3)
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
                L = s; R = s
            }

            outL[i] = max(-0.88, min(0.88, L))
            outR[i] = max(-0.88, min(0.88, R))
        }
    }
}
