import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Native Horological Celestial Sundial (`浑天日晷 · 穹顶天象仪`) renderer for **万象 (Wanxiang / Weather)**
/// (`JadeDeclarativeNode.weatherDeck`), built 100% on `WeavePivot/DesignSystem/Horology/` SSOT:
/// - **Island Bento (`1×1 · 2×1 · 1×2 · 2×2`)**: Full-bleed `JadeInstrumentObsidianShell` (4 corner screws,
///   3-persona `IslandSurfaceStyle` linkage, flush 45° refresh crown, 180° 3D `1×1` flip telemetry cross).
/// - **Notch-Fused Observatory Compartment**: Dynamic-height Obsidian Gold deck with recessed CNC city rail,
///   expandable instant-autocomplete add-city engraver, wide solar vault arc, 6-hour ribbon, and 5-day mercury bars.
/// - **Song Celadon Menu-Bar Popover / Control Center**: Thick-rimmed Song Celadon Light & Dark adaptation
///   (zero `.muttonFatWhite`, zero double-framing when `showsCardFrame == false`), plus bespoke Observatory Mist Shutter.
/// - Strict `0%` idle CPU: zero `.repeatForever`, zero `TimelineView`, zero `.shadow(.inner)`, zero `.clear` fade banding.
public struct JadeObsidianWeatherDeckView: View {
    public let pluginID: String
    public let surfaceID: String
    public let model: JadeWeatherDeckModel
    public let crownColor: Color
    public let compactControlCenterCard: Bool
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.jadeSurfacePalette) var surfacePalette
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.islandSurfaceStyle) var islandSurfaceStyle

    @State var isCompactFlipped: Bool = false
    @State var isDeckHovered: Bool = false
    @State var isAddCityExpanded: Bool = false
    @State var addCityQuery: String = ""
    @State var highlightedSuggestionIndex: Int = 0

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeWeatherDeckModel,
        crownColor: Color = JadeObsidianPalette.champagne,
        compactControlCenterCard: Bool = false,
        resolveText: @escaping (String) -> String,
        onAction: @escaping @MainActor (JadeDeclarativeActionEvent) -> Void
    ) {
        self.pluginID = pluginID
        self.surfaceID = surfaceID
        self.model = model
        self.crownColor = crownColor
        self.compactControlCenterCard = compactControlCenterCard
        self.resolveText = resolveText
        self.onAction = onAction
    }

    // MARK: - Pure Testable Horological Helpers (Zero Timer, Offline)

    /// Returns whether the `1×1` Celestial Sundial flips on tap (all non-Mist states).
    public static func compact1x1AllowsFlip(model: JadeWeatherDeckModel) -> Bool {
        model.status != .mistRedacted
    }

    /// Normalizes solar vault progress into `[0.06, 0.94]`, providing a calm condition fallback when nil.
    public static func normalizedSolarProgress(_ progress: Double?, condition: JadeWeatherCondition) -> Double {
        if let progress, progress.isFinite {
            return max(0.06, min(0.94, progress))
        }
        return condition == .clearNight ? 0.84 : 0.56
    }

    /// Compacts `"H:26° L:17°"` or `"H:26°C L:17°C"` into concise `"17°/26°"` for dense horological dials.
    public static func compactHighLowText(from raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let pattern = #"[-+]?\d+(?:\.\d+)?°"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return raw
        }
        let range = NSRange(raw.startIndex..., in: raw)
        let matches = regex.matches(in: raw, range: range).compactMap { match -> String? in
            guard let swiftRange = Range(match.range, in: raw) else { return nil }
            return String(raw[swiftRange])
        }
        guard matches.count >= 2 else { return raw }
        let upper = raw.uppercased()
        if upper.contains("H:") && upper.contains("L:") {
            return "\(matches[1])/\(matches[0])"
        }
        return "\(matches[0])/\(matches[1])"
    }

    /// Computes normalized filament heights in `[0.24, 1.0]` for the `2×1` vertical golden thermal filaments.
    public static func hourlyFilamentFractions(for points: [JadeWeatherHourlyPoint]) -> [Double] {
        guard !points.isEmpty else { return [] }
        let values = points.map { parseTemperatureValue($0.temperatureLabel) }
        let valid = values.compactMap { $0 }
        guard let minVal = valid.min(), let maxVal = valid.max() else {
            return Array(repeating: 0.58, count: points.count)
        }
        let span = max(1.0, maxVal - minVal)
        return values.map { val in
            guard let val else { return 0.55 }
            let normalized = (val - minVal) / span
            return max(0.24, min(1.0, 0.24 + normalized * 0.76))
        }
    }

    private static func parseTemperatureValue(_ label: String) -> Double? {
        let allowed = CharacterSet(charactersIn: "-+0123456789.")
        let filtered = String(label.unicodeScalars.filter { allowed.contains($0) })
        return Double(filtered)
    }

    /// Ranks local city suggestions instantaneously (0 ms, offline) across Chinese characters,
    /// English names, full pinyin, initials, and region subtitles.
    public nonisolated static func matchingCitySuggestions(
        query: String,
        from suggestions: [JadeWeatherCitySuggestion],
        limit: Int = 6
    ) -> [JadeWeatherCitySuggestion] {
        guard !suggestions.isEmpty, limit > 0 else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty {
            let unadded = suggestions.filter { !$0.isAdded }
            let pool = unadded.isEmpty ? suggestions : unadded
            return Array(pool.prefix(limit))
        }

        let compactQuery = trimmed.replacingOccurrences(of: " ", with: "")
        var scored: [(score: Int, index: Int, item: JadeWeatherCitySuggestion)] = []
        scored.reserveCapacity(min(suggestions.count, 24))

        for (idx, item) in suggestions.enumerated() {
            let nameLower = item.name.lowercased()
            let idLower = item.id.lowercased()
            let subtitleLower = item.subtitle?.lowercased() ?? ""
            let aliases = item.aliases.map { $0.lowercased() }

            var rank: Int?
            if nameLower == trimmed || idLower == compactQuery || aliases.contains(trimmed) || aliases.contains(compactQuery) {
                rank = 0
            } else if nameLower.hasPrefix(trimmed)
                || idLower.hasPrefix(compactQuery)
                || aliases.contains(where: { $0.hasPrefix(trimmed) || $0.hasPrefix(compactQuery) }) {
                rank = 1
            } else if nameLower.contains(trimmed)
                || subtitleLower.contains(trimmed)
                || aliases.contains(where: { $0.contains(trimmed) || $0.contains(compactQuery) }) {
                rank = 2
            }

            if let rank {
                let addedPenalty = item.isAdded ? 1 : 0
                scored.append((rank * 2 + addedPenalty, idx, item))
            }
        }

        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score < rhs.score }
            return lhs.index < rhs.index
        }
        return Array(scored.prefix(limit).map(\.item))
    }

    nonisolated static func looksLikeCoordinateQuery(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let pattern = #"^-?\d+(?:\.\d+)?\s*[,，\s]\s*-?\d+(?:\.\d+)?$"#
        let namedPattern = #"^.+?\s+-?\d+(?:\.\d+)?\s*[,，\s]\s*-?\d+(?:\.\d+)?$"#
        return trimmed.range(of: pattern, options: .regularExpression) != nil
            || trimmed.range(of: namedPattern, options: .regularExpression) != nil
    }

    // MARK: - Resolved Horology SSOT Palette & State

    var isCeladonPresentation: Bool {
        compactControlCenterCard || surfacePalette == .celadon
    }

    var activePalette: JadeInstrumentPalette {
        if isCeladonPresentation {
            return .celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        }
        return .obsidianGold(islandSurfaceStyle: islandSurfaceStyle, reduceTransparency: reduceTransparency)
    }

    var chroma: WeatherConditionChroma {
        .resolve(condition: model.condition, palette: activePalette)
    }

    var statusJewelTone: JadeInstrumentJewelTone {
        switch model.status {
        case .live, .mistRedacted: .emerald
        case .preview, .offline: .amber
        case .error: .cinnabar
        }
    }

    var isOfflineOrError: Bool {
        model.status == .offline || model.status == .error
    }

    var resolvedSolarProgress: Double {
        Self.normalizedSolarProgress(model.solarProgress, condition: model.condition)
    }

    var compactHighLow: String? {
        Self.compactHighLowText(from: model.highLowLabel)
    }

    // MARK: - Body

    public var body: some View {
        Group {
            if model.status == .mistRedacted {
                WanxiangMistShutterView(
                    palette: activePalette,
                    cornerRadius: 20,
                    caption: resolveText("island.action.mist"),
                    showsOuterShell: model.layout != .compartment || model.showsCardFrame
                )
                .frame(
                    maxWidth: .infinity,
                    minHeight: model.layout == .compartment ? 148 : nil,
                    maxHeight: model.layout == .compartment ? nil : .infinity
                )
            } else if model.layout == .compartment {
                compartmentObservatoryDeck
            } else {
                bentoObservatoryMatrix
            }
        }
        .animation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion), value: model.condition)
        .animation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion), value: model.locationName)
        .onChange(of: model.status) { _, newStatus in
            if newStatus == .mistRedacted {
                isCompactFlipped = false
                isAddCityExpanded = false
                addCityQuery = ""
            }
        }
        .onHover { hovering in
            if hovering {
                guard !JadeScrollActivity.shared.isScrolling else { return }
                isDeckHovered = true
            } else {
                isDeckHovered = false
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            model.status == .mistRedacted
                ? resolveText("island.action.mist")
                : "\(resolveText(model.locationName)) \(model.temperatureLabel) \(resolveText(model.conditionLabel))"
        )
    }

    func toneJewel(_ tone: JadeDeclarativeTone) -> JadeInstrumentJewelTone {
        switch tone {
        case .jade, .emerald: .emerald
        case .amber: .amber
        case .destructive: .cinnabar
        case .blue, .muted: .emerald
        }
    }

    func fireAction(_ actionID: String) {
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID
            )
        )
    }
}
