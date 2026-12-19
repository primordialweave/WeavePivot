import AppKit
import Foundation

/// Pure in-memory 48 kHz / 16-bit PCM acoustic synthesizer for WeavePivot's signature Celadon Jade micro-sounds
/// (`MOTION_STANDARD.md §8.4`).
///
/// Design invariants:
/// - **Zero external audio assets**: All 5 cues (`48–115 ms`) are synthesized deterministically in memory on first demand.
/// - **Zero idle CPU / memory when muted**: `NSSound` prototypes are lazily cached only when an audible cue fires.
/// - **Strict respect for accessibility & user preferences**: Decorative transition cues (`islandBloom`, `liquidSwallow`)
///   auto-mute under `Reduce Motion`; all cues honor `soundEffectsEnabled` and automated test / smoke silence.
public enum JadeAcousticCue: String, CaseIterable, Sendable, Equatable {
    /// `55 ms` warm hollow celadon knock when a deep trackpad pull breaches the Weave Island threshold.
    case islandBloom
    /// `72 ms` soft water-into-jade-cup harmonic resonance at the peak frame of `Liquid Swallow` capture arrival.
    case liquidSwallow
    /// `48 ms` crisp nephrite stone settle tap when a dragged card or action docks cleanly.
    case jadeSettle
    /// `115 ms` gentle open-fifth celadon bell chord when a serial Weave Flow or Focus Timer completes.
    case flowChime
    /// `88 ms` muted dark-wood dampened double-tap on a soft validation/step fault.
    case softFault

    /// Whether the cue is purely decorative motion accompaniment and should silence when `Reduce Motion` is enabled.
    public var mutesUnderReduceMotion: Bool {
        switch self {
        case .islandBloom, .liquidSwallow:
            true
        case .jadeSettle, .flowChime, .softFault:
            false
        }
    }

    /// Cue duration in seconds (`<= 0.120 s` per `MOTION_STANDARD §8.4`).
    public var durationSeconds: Double {
        switch self {
        case .islandBloom: 0.055
        case .liquidSwallow: 0.072
        case .jadeSettle: 0.048
        case .flowChime: 0.115
        case .softFault: 0.088
        }
    }
}

/// Pure deterministic WAV generator exposed for headless `WeaveCoreTests` verification without touching `NSSound` hardware.
public enum JadeAcousticSynthesizer {
    public static let sampleRate: Int = 48_000

    /// Synthesizes a valid mono 16-bit Little-Endian RIFF/WAVE payload (`44-byte` header + PCM samples).
    public static func synthesizeWAVData(for cue: JadeAcousticCue) -> Data {
        let duration = cue.durationSeconds
        let frameCount = max(1, Int((duration * Double(sampleRate)).rounded()))
        let invRate = 1.0 / Double(sampleRate)
        var pcmBytes = Data(capacity: frameCount * 2)

        for index in 0..<frameCount {
            let t = Double(index) * invRate
            let u = min(1.0, max(0.0, t / duration))
            // Smooth 2.5 ms cosine attack + 4 ms tail taper prevents speaker click/DC pop artifacts.
            let attack = min(1.0, t / 0.0025)
            let attackGain = 0.5 - 0.5 * cos(.pi * attack)
            let tailFade = u > 0.92 ? max(0.0, (1.0 - u) / 0.08) : 1.0

            let rawSample: Double
            switch cue {
            case .islandBloom:
                // Warm low-mid jade vessel knock: gentle upward pitch glide (420 -> 540 Hz) + octave shimmer.
                let freq = 420.0 + 120.0 * (1.0 - exp(-t * 48.0))
                let env = exp(-t * 58.0)
                let body = sin(2.0 * .pi * freq * t) * 0.74
                let overtone = sin(2.0 * .pi * (freq * 2.02) * t) * exp(-t * 95.0) * 0.26
                rawSample = (body + overtone) * env * 0.24

            case .liquidSwallow:
                // Droplet absorbed into celadon cup: soft pitch dip + rising harmonic bell (510 -> 760 Hz).
                let phase = 2.0 * .pi * (510.0 * t + 1850.0 * t * t)
                let env = exp(-t * 44.0)
                let fundamental = sin(phase) * 0.72
                let fifth = sin(phase * 1.498) * exp(-t * 72.0) * 0.28
                rawSample = (fundamental + fifth) * env * 0.25

            case .jadeSettle:
                // Crisp nephrite stone-on-slate settle: fast porcelain transient + pure 980 Hz ring.
                let env = exp(-t * 82.0)
                let toneA = sin(2.0 * .pi * 980.0 * t) * 0.68
                let toneB = sin(2.0 * .pi * 1472.0 * t) * exp(-t * 130.0) * 0.32
                rawSample = (toneA + toneB) * env * 0.22

            case .flowChime:
                // Serene two-note open-fifth celadon chime (C5 523.25 Hz -> G5 783.99 Hz staggered by 24 ms).
                let env1 = exp(-t * 28.0)
                let note1 = sin(2.0 * .pi * 523.25 * t) * env1 * 0.52
                let overtone1 = sin(2.0 * .pi * 1046.5 * t) * exp(-t * 52.0) * 0.14
                var note2 = 0.0
                if t >= 0.024 {
                    let t2 = t - 0.024
                    let a2 = min(1.0, t2 / 0.0025)
                    let g2 = (0.5 - 0.5 * cos(.pi * a2)) * exp(-t2 * 30.0)
                    note2 = (sin(2.0 * .pi * 783.99 * t2) * 0.56 + sin(2.0 * .pi * 1567.98 * t2) * 0.14) * g2
                }
                rawSample = (note1 + overtone1 + note2) * 0.26

            case .softFault:
                // Low, non-jarring muted wood double-pulse (235 Hz -> 185 Hz) replacing harsh system "Basso".
                let freq = t < 0.038 ? 235.0 : 185.0
                let localT = t < 0.038 ? t : (t - 0.038)
                let localAttack = min(1.0, localT / 0.002)
                let env = localAttack * exp(-localT * 62.0)
                rawSample = (sin(2.0 * .pi * freq * localT) * 0.82 + sin(2.0 * .pi * freq * 1.5 * localT) * 0.18) * env * 0.24
            }

            let shaped = max(-0.98, min(0.98, rawSample * attackGain * tailFade))
            let quantized = Int16((shaped * Double(Int16.max)).rounded())
            var leSample = quantized.littleEndian
            withUnsafeBytes(of: &leSample) { pcmBytes.append(contentsOf: $0) }
        }

        return wrapRIFFWaveHeader(pcmData: pcmBytes, sampleRate: UInt32(sampleRate), channels: 1, bitsPerSample: 16)
    }

    private static func wrapRIFFWaveHeader(
        pcmData: Data,
        sampleRate: UInt32,
        channels: UInt16,
        bitsPerSample: UInt16
    ) -> Data {
        let byteRate = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        let subchunk2Size = UInt32(pcmData.count)
        let chunkSize = 36 &+ subchunk2Size

        var header = Data(capacity: 44 + pcmData.count)
        header.append(contentsOf: "RIFF".utf8)
        appendLE(chunkSize, to: &header)
        header.append(contentsOf: "WAVE".utf8)
        header.append(contentsOf: "fmt ".utf8)
        appendLE(UInt32(16), to: &header)     // PCM fmt chunk size
        appendLE(UInt16(1), to: &header)      // AudioFormat = 1 (Linear PCM)
        appendLE(channels, to: &header)
        appendLE(sampleRate, to: &header)
        appendLE(byteRate, to: &header)
        appendLE(blockAlign, to: &header)
        appendLE(bitsPerSample, to: &header)
        header.append(contentsOf: "data".utf8)
        appendLE(subchunk2Size, to: &header)
        header.append(pcmData)
        return header
    }

    private static func appendLE<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }
}

/// Main-actor acoustic playback service caching synthesized `NSSound` prototypes for `< 2 ms` trigger latency.
@MainActor
public final class JadeAcousticService {
    public static let shared = JadeAcousticService()

    private var cachedPrototypes: [JadeAcousticCue: NSSound] = [:]

    public init() {}

    /// Plays a Celadon Jade micro-sound if `enabled` is true, `automated` is false, and accessibility rules allow it.
    /// Returns `true` when playback was dispatched, or `false` when gated off.
    @discardableResult
    public func play(
        _ cue: JadeAcousticCue,
        enabled: Bool,
        reduceMotion: Bool,
        automated: Bool = false
    ) -> Bool {
        guard enabled, !automated else { return false }
        if reduceMotion && cue.mutesUnderReduceMotion {
            return false
        }
        guard NSApp != nil,
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
            // Still allow deterministic unit testing of gating via `shouldPlay`, while avoiding audio hardware pokes in headless runners.
            return false
        }
        let prototype: NSSound
        if let existing = cachedPrototypes[cue] {
            prototype = existing
        } else {
            let wav = JadeAcousticSynthesizer.synthesizeWAVData(for: cue)
            guard let created = NSSound(data: wav) else { return false }
            cachedPrototypes[cue] = created
            prototype = created
        }
        if let copy = prototype.copy() as? NSSound {
            return copy.play()
        }
        if prototype.isPlaying {
            prototype.stop()
        }
        return prototype.play()
    }

    /// Pure gate predicate for unit testing preference, automation, and `Reduce Motion` coupling.
    public nonisolated static func shouldPlay(
        _ cue: JadeAcousticCue,
        enabled: Bool,
        reduceMotion: Bool,
        automated: Bool
    ) -> Bool {
        guard enabled, !automated else { return false }
        if reduceMotion && cue.mutesUnderReduceMotion {
            return false
        }
        return true
    }
}
