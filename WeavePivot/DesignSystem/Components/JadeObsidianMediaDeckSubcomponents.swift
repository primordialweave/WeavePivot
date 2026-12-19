import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Obsidian Vinyl Turntable Platter & Tonearm

struct ObsidianTurntablePlatter: View {
    let size: CGFloat
    let isPlaying: Bool
    let vinylSpinning: Bool
    let showTonearm: Bool
    let appIcon: NSImage?
    let sourceIconName: String
    let accentColor: Color
    let champagne: Color
    let champagneBright: Color

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // Spinning vinyl platter
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(red: 0.085, green: 0.095, blue: 0.092),
                                Color(red: 0.032, green: 0.038, blue: 0.036),
                                Color(red: 0.058, green: 0.068, blue: 0.065)
                            ],
                            center: .center,
                            startRadius: size * 0.12,
                            endRadius: size * 0.52
                        )
                    )

                // Diagonal specular vinyl sheen
                Circle()
                    .fill(
                        AngularGradient(
                            gradient: Gradient(stops: [
                                .init(color: Color.clear, location: 0.0),
                                .init(color: Color.white.opacity(0.11), location: 0.11),
                                .init(color: Color.clear, location: 0.23),
                                .init(color: Color.clear, location: 0.50),
                                .init(color: champagne.opacity(0.08), location: 0.61),
                                .init(color: Color.clear, location: 0.73),
                                .init(color: Color.clear, location: 1.0)
                            ]),
                            center: .center
                        )
                    )

                // Concentric LP micro-grooves
                Circle()
                    .strokeBorder(Color.white.opacity(0.085), lineWidth: 0.55)
                    .padding(size * 0.09)
                Circle()
                    .strokeBorder(Color.white.opacity(0.065), lineWidth: 0.55)
                    .padding(size * 0.17)
                Circle()
                    .strokeBorder(Color.white.opacity(0.055), lineWidth: 0.55)
                    .padding(size * 0.25)

                // Subtle specular outer disc edge (no competing bright gold ring)
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.22), Color.white.opacity(0.05), Color.black.opacity(0.45)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )

                // Center label & spindle
                if let appIcon {
                    Image(nsImage: appIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: size * 0.42, height: size * 0.42)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(champagne.opacity(0.45), lineWidth: 0.75))
                } else {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [champagneBright.opacity(0.88), champagne.opacity(0.76), JadeObsidianPalette.burnishedGold.opacity(0.82)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: size * 0.34, height: size * 0.34)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.black.opacity(0.28), lineWidth: 0.75)
                            )

                        JadeIcon(
                            name: JadeIconName.resolve(sourceIconName, fallback: .music),
                            size: max(10, size * 0.17),
                            style: .engraved,
                            monochromeColor: JadeObsidianPalette.obsidianGlyph
                        )
                    }
                }
            }
            .frame(width: size, height: size)
            .rotationEffect(.degrees(vinylSpinning ? 360 : 0))
            .shadow(
                color: isPlaying ? accentColor.opacity(0.22) : Color.black.opacity(0.48),
                radius: size > 70 ? 8 : 4,
                y: 3
            )

            // Minimalist pivoting champagne-gold tonearm
            if showTonearm {
                let pivotSize = max(7, size * 0.11)
                let armLength = size * 0.44
                ZStack(alignment: .top) {
                    // Arm wand + stylus head
                    VStack(spacing: 0) {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [champagneBright, champagne.opacity(0.75)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: max(1.5, size * 0.022), height: armLength)

                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(champagneBright)
                            .frame(width: max(3.5, size * 0.052), height: max(5.5, size * 0.08))
                            .rotationEffect(.degrees(16))
                            .offset(x: -1, y: -1)
                    }
                    .offset(y: pivotSize * 0.5)
                    .rotationEffect(.degrees(isPlaying ? 26 : 6), anchor: .top)

                    // Gimbal pivot cap
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [champagneBright, champagne.opacity(0.65)],
                                center: .topLeading,
                                startRadius: 1,
                                endRadius: pivotSize * 0.65
                            )
                        )
                        .frame(width: pivotSize, height: pivotSize)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.45), lineWidth: 0.6))
                }
                .offset(x: size * 0.04, y: size * 0.03)
                .allowsHitTesting(false)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Stable Image Cache & Isolated Rhythm Leaf Views

/// Bounded main-actor image cache keyed by a compact content digest so SwiftUI `Image(nsImage:)`
/// keeps stable object identity without retaining multi-kilobyte base64 strings as cache keys.
@MainActor
final class MediaDeckImageCache {
    static let shared = MediaDeckImageCache()

    private let artworkCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 16
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()

    private let appIconCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 32
        return cache
    }()

    private static func compactDigestKey(for payload: String) -> NSString {
        var h1: UInt64 = 14_695_981_039_346_656_037
        var h2: UInt64 = 14_695_981_039_346_656_037 ^ 0x9E37_79B9_7F4A_7C15
        var count = 0
        for byte in payload.utf8 {
            h1 ^= UInt64(byte)
            h1 &*= 1_099_511_628_211
            h2 ^= UInt64(byte) &+ UInt64(count & 0xFF)
            h2 &*= 1_099_511_628_211
            count += 1
        }
        return "\(count):\(String(h1, radix: 16)):\(String(h2, radix: 16))" as NSString
    }

    func artworkImage(for base64: String) -> NSImage? {
        let key = Self.compactDigestKey(for: base64)
        if let cached = artworkCache.object(forKey: key) {
            return cached
        }
        guard let data = Data(base64Encoded: base64),
              let decoded = NSImage(data: data) else {
            return nil
        }
        artworkCache.setObject(decoded, forKey: key, cost: data.count)
        return decoded
    }

    func appIcon(for path: String) -> NSImage? {
        let key = path as NSString
        if let cached = appIconCache.object(forKey: key) {
            return cached
        }
        let icon = NSWorkspace.shared.icon(forFile: path)
        appIconCache.setObject(icon, forKey: key)
        return icon
    }
}

/// Self-contained 3-bar equalizer badge drawn in a single synchronous `Canvas` leaf.
/// Stays static when the sibling waveform scrubber already drives the active rhythm animation.
struct MediaRhythmEqualizerPill: View {
    let isPlaying: Bool
    let animate: Bool
    let reduceMotion: Bool
    let reduceTransparency: Bool
    let trackKey: String
    let champagne: Color
    let champagneBright: Color
    let solidSurface: Color

    @Environment(\.jadeWarmTabActivity) private var warmTabActivity
    @State private var isSurfaceActive = true
    @State private var phase: Double = 0

    private var shouldAnimate: Bool {
        isSurfaceActive && isPlaying && animate && !reduceMotion
    }

    private var tickIdentity: String {
        "\(shouldAnimate)|\(trackKey)"
    }

    var body: some View {
        let active = shouldAnimate
        let h0: CGFloat = active ? CGFloat(3.5 + 6.5 * (0.5 + 0.5 * sin(phase * 1.45))) : 5.0
        let h1: CGFloat = active ? CGFloat(4.0 + 6.8 * (0.5 + 0.5 * sin(phase * 1.85 + 1.65))) : 8.5
        let h2: CGFloat = active ? CGFloat(3.5 + 6.2 * (0.5 + 0.5 * cos(phase * 1.60 + 0.85))) : 6.5
        let heights: [CGFloat] = [h0, h1, h2]

        Canvas { context, size in
            let barWidth: CGFloat = 2
            let spacing: CGFloat = 1.5
            for (index, barHeight) in heights.enumerated() {
                let x = CGFloat(index) * (barWidth + spacing)
                let rect = CGRect(x: x, y: size.height - barHeight, width: barWidth, height: barHeight)
                let path = Path(roundedRect: rect, cornerRadius: barWidth * 0.5)
                context.fill(path, with: .color(champagneBright))
            }
        }
        .frame(width: 9, height: 11)
        .padding(.horizontal, 4)
        .padding(.vertical, 2.5)
        .background(
            reduceTransparency ? solidSurface : Color.black.opacity(0.68),
            in: Capsule(style: .circular)
        )
        .overlay(
            Capsule().strokeBorder(
                champagne.opacity(reduceTransparency ? 0.58 : 0.32),
                lineWidth: 0.5
            )
        )
        .onAppear {
            isSurfaceActive = warmTabActivity.isActive
        }
        .onJadeWarmTabActiveChange(initial: true) { active in
            isSurfaceActive = active
        }
        .task(id: tickIdentity) {
            guard shouldAnimate else {
                phase = 0
                return
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(220), tolerance: .milliseconds(25))
                guard !Task.isCancelled else { break }
                phase += 0.95
            }
        }
    }
}

/// Self-contained waveform bars leaf rendered via a single synchronous `Canvas` pass (no per-bar
/// SwiftUI layout diffing) at a modest ~4.5 Hz cadence while playing.
struct MediaRhythmWaveformBars: View {
    let samples: [Double]
    let barHeight: CGFloat
    let fraction: Double
    let headIndex: Int
    let hasKnownDuration: Bool
    let isPlaying: Bool
    let reduceMotion: Bool
    let reduceTransparency: Bool
    let trackKey: String
    let champagne: Color
    let champagneBright: Color
    let solidUnplayedFill: Color

    @Environment(\.jadeWarmTabActivity) private var warmTabActivity
    @State private var isSurfaceActive = true
    @State private var phase: Double = 0

    private var shouldAnimate: Bool {
        isSurfaceActive && isPlaying && !reduceMotion
    }

    private var tickIdentity: String {
        "\(shouldAnimate)|\(trackKey)"
    }

    var body: some View {
        let barCount = samples.count
        let unplayedColor = reduceTransparency ? solidUnplayedFill : Color.white.opacity(0.18)
        let ambientPlayingColor = reduceTransparency
            ? champagne.opacity(0.62)
            : champagne.opacity(0.42)
        let playedColor = champagne.opacity(reduceTransparency ? 0.96 : 0.88)

        Canvas { context, size in
            guard barCount > 0, size.width > 0, size.height > 0 else { return }
            let spacing: CGFloat = 2
            let totalSpacing = spacing * CGFloat(max(0, barCount - 1))
            let barWidth = max(1.5, (size.width - totalSpacing) / CGFloat(barCount))
            let cornerRadius = barWidth * 0.5

            for index in 0..<barCount {
                let barProgress = (Double(index) + 0.5) / Double(barCount)
                let isPlayed = hasKnownDuration && fraction > 0 && barProgress <= fraction
                let isHead = hasKnownDuration && fraction > 0 && index == headIndex
                let amp = rhythmicBarAmplitude(
                    base: samples[index],
                    index: index,
                    isPlayed: isPlayed || (!hasKnownDuration && isPlaying),
                    distanceFromHead: hasKnownDuration ? abs(index - headIndex) : 2
                )
                let barFill: Color
                if isHead {
                    barFill = champagneBright
                } else if isPlayed {
                    barFill = playedColor
                } else if !hasKnownDuration && isPlaying {
                    barFill = ambientPlayingColor
                } else {
                    barFill = unplayedColor
                }
                let h = max(2.5, min(size.height, barHeight * amp))
                let x = CGFloat(index) * (barWidth + spacing)
                let y = (size.height - h) * 0.5
                let rect = CGRect(x: x, y: y, width: barWidth, height: h)
                context.fill(Path(roundedRect: rect, cornerRadius: cornerRadius), with: .color(barFill))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            isSurfaceActive = warmTabActivity.isActive
        }
        .onJadeWarmTabActiveChange(initial: true) { active in
            isSurfaceActive = active
        }
        .task(id: tickIdentity) {
            guard shouldAnimate else {
                phase = 0
                return
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(220), tolerance: .milliseconds(25))
                guard !Task.isCancelled else { break }
                phase += 0.95
            }
        }
    }

    private func rhythmicBarAmplitude(
        base: Double,
        index: Int,
        isPlayed: Bool,
        distanceFromHead: Int
    ) -> Double {
        guard shouldAnimate else { return base }
        let idx = Double(index)
        let primaryBeat = sin(phase * 1.15 - idx * 0.42)
        let harmonicRipple = cos(phase * 2.05 + idx * 0.78)
        let transientShimmer = sin(phase * 3.10 - idx * 1.15)
        let wave = primaryBeat * 0.52 + harmonicRipple * 0.30 + transientShimmer * 0.18
        let headBoost: Double = distanceFromHead <= 2 ? (0.16 - Double(distanceFromHead) * 0.04) : 0
        let modulationScale: Double = isPlayed ? 0.34 : 0.18
        return max(0.16, min(1.0, base + wave * modulationScale + headBoost))
    }
}
