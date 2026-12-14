import AppKit
import SwiftUI
#if canImport(WeaveDesignSystem)
import WeaveDesignSystem
#endif
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

/// Sculpted bamboo / ebony-gold slats (`青竹简牍 / 玄木金简`) with staggered arched slat tips,
/// subtle bamboo node marks, and woven twin binding cords (`韦编`).
public struct WeftBambooBacking: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    public let reduceTransparency: Bool
    public var slatCount = 5
    public var showsCords = true
    public var showsArchedTips = true

    public init(
        reduceTransparency: Bool,
        slatCount: Int = 5,
        showsCords: Bool = true,
        showsArchedTips: Bool = true
    ) {
        self.reduceTransparency = reduceTransparency
        self.slatCount = slatCount
        self.showsCords = showsCords
        self.showsArchedTips = showsArchedTips
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let isObsidianGold = surfacePalette == .obsidianGold
        let highlight: Color = isObsidianGold
            ? Color(red: 0.165, green: 0.152, blue: 0.128)
            : (isDark ? Color(red: 0.132, green: 0.228, blue: 0.196) : Color(red: 0.946, green: 0.976, blue: 0.954))
        let shadow: Color = isObsidianGold
            ? Color(red: 0.088, green: 0.082, blue: 0.070)
            : (isDark ? Color(red: 0.068, green: 0.132, blue: 0.116) : Color(red: 0.842, green: 0.912, blue: 0.874))
        let groove: Color = isObsidianGold
            ? Color(red: 0.038, green: 0.035, blue: 0.030)
            : (isDark ? Color(red: 0.040, green: 0.072, blue: 0.064) : Color(red: 0.68, green: 0.80, blue: 0.75))
        let nodeMark: Color = isObsidianGold
            ? Color(red: 214.0 / 255.0, green: 174.0 / 255.0, blue: 102.0 / 255.0).opacity(0.14)
            : (isDark ? Color.white.opacity(0.06) : Color(red: 0.42, green: 0.62, blue: 0.54).opacity(0.24))

        HStack(spacing: 0) {
            ForEach(0..<slatCount, id: \.self) { index in
                let slatRadius: CGFloat = showsArchedTips ? 2.6 : 0
                let slatShape = RoundedRectangle(cornerRadius: slatRadius, style: .continuous)
                // Gentle handcrafted vertical stagger (0 / 1.4pt) on alternating slats
                let tipInset: CGFloat = showsArchedTips && !index.isMultiple(of: 2) ? 1.4 : 0

                ZStack {
                    if reduceTransparency {
                        slatShape.fill(index.isMultiple(of: 2) ? highlight : shadow)
                    } else {
                        slatShape.fill(
                            LinearGradient(
                                colors: [shadow, highlight, highlight, shadow],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                    }

                    // Subtle bamboo joint / wood-grain node ring (`竹节横纹`)
                    GeometryReader { geo in
                        let ratio: CGFloat = index.isMultiple(of: 2) ? 0.34 : 0.64
                        VStack(spacing: 0.8) {
                            Rectangle().fill(nodeMark).frame(height: 0.7)
                            Rectangle().fill(Color.black.opacity(isDark ? 0.22 : 0.05)).frame(height: 0.6)
                        }
                        .offset(y: geo.size.height * ratio)
                    }
                    .clipShape(slatShape)
                }
                .padding(.vertical, tipInset)

                if index < slatCount - 1 {
                    Rectangle()
                        .fill(groove)
                        .frame(width: 1.0)
                        .padding(.vertical, showsArchedTips ? 2.2 : 0)
                }
            }
        }
        .overlay {
            if showsCords {
                let gold = Self.cordColor(isDark: isDark, isObsidianGold: isObsidianGold)
                VStack(spacing: 0) {
                    cord(gold, isDark: isDark)
                    Spacer(minLength: 0)
                    cord(gold, isDark: isDark)
                }
                .padding(.vertical, 8)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    public static func cordColor(isDark: Bool, isObsidianGold: Bool = false) -> Color {
        if isObsidianGold {
            return Color(red: 214.0 / 255.0, green: 174.0 / 255.0, blue: 102.0 / 255.0)
        }
        return isDark ? Color(red: 0.64, green: 0.54, blue: 0.34) : Color(red: 0.66, green: 0.56, blue: 0.34)
    }

    public static func wellColor(isDark: Bool, opaque: Bool, isObsidianGold: Bool = false) -> Color {
        if isObsidianGold {
            return opaque
                ? Color(red: 0.072, green: 0.068, blue: 0.062)
                : Color(red: 0.045, green: 0.042, blue: 0.038).opacity(0.68)
        }
        if opaque {
            return isDark ? Color(red: 0.058, green: 0.098, blue: 0.087) : Color(red: 0.97, green: 0.985, blue: 0.975)
        }
        return isDark ? Color(red: 0.035, green: 0.072, blue: 0.064).opacity(0.56) : Color.white.opacity(0.68)
    }

    private func cord(_ color: Color, isDark: Bool) -> some View {
        ZStack {
            // Double-strand hemp / gold silk binding line (`韦编双线`)
            VStack(spacing: 1.0) {
                Rectangle().fill(color.opacity(0.78)).frame(height: 0.9)
                Rectangle().fill(color.opacity(0.45)).frame(height: 0.7)
            }
            HStack(spacing: 0) {
                ForEach(0..<slatCount, id: \.self) { index in
                    Spacer(minLength: 0)
                    if index < slatCount - 1 {
                        // Interlaced binding knot bridging each slat gap
                        ZStack {
                            RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                                .fill(color)
                                .frame(width: 5.2, height: 3.0)
                            Rectangle()
                                .fill(Color.black.opacity(isDark ? 0.32 : 0.14))
                                .frame(width: 1.0, height: 3.0)
                        }
                    }
                }
            }
        }
    }
}

/// Carved square language seal stamp (`方印语言章`) perched at the bottom-right of a bamboo code slip.
public struct WeftBambooLanguageSeal: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    public let tag: String
    public var fontSize: CGFloat = 8

    public init(tag: String, fontSize: CGFloat = 8) {
        self.tag = tag
        self.fontSize = fontSize
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let isObsidianGold = surfacePalette == .obsidianGold
        let outerShape = RoundedRectangle(cornerRadius: 3.0, style: .continuous)
        let innerShape = RoundedRectangle(cornerRadius: 1.8, style: .continuous)
        let borderColor = isObsidianGold
            ? Color(red: 214.0 / 255.0, green: 174.0 / 255.0, blue: 102.0 / 255.0)
            : WeftBambooBacking.cordColor(isDark: isDark)
        let fillColor = isObsidianGold
            ? Color(red: 0.105, green: 0.096, blue: 0.082)
            : (isDark ? Color(red: 0.055, green: 0.115, blue: 0.102) : Color(red: 0.985, green: 0.982, blue: 0.962))
        let inkColor = isObsidianGold
            ? Color(red: 0.96, green: 0.85, blue: 0.62)
            : (isDark ? Color(red: 0.95, green: 0.84, blue: 0.60) : Color(red: 0.12, green: 0.35, blue: 0.27))

        Text(tag)
            .font(.system(size: fontSize, weight: .bold, design: .monospaced))
            .foregroundStyle(inkColor)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 2.0)
            .background(outerShape.fill(fillColor))
            .overlay {
                ZStack {
                    outerShape.strokeBorder(borderColor.opacity(0.88), lineWidth: 0.85)
                    innerShape.strokeBorder(borderColor.opacity(0.32), lineWidth: 0.45).padding(1.5)
                }
            }
            .allowsHitTesting(false)
    }
}

/// Loads only a small local prefix for visible source cards. The request keys the view state,
/// so a reused inspector cannot briefly show the previous file's text.
public enum WeftSourcePreview: Sendable {
    case source(String?)
    case media
}

private struct WeftSourceExcerptRequest: Equatable, Sendable {
    let bookmark: Data
    let path: String
    let updatedAt: Date
}

public struct WeftSourceExcerptView<Content: View>: View {
    public let asset: WeaveAsset
    public let limit: Int
    public let isMasked: Bool
    @ViewBuilder public let content: (WeftSourcePreview) -> Content

    @State private var loaded: (WeftSourceExcerptRequest, WeftSourcePreview)?

    public init(
        asset: WeaveAsset,
        limit: Int,
        isMasked: Bool,
        @ViewBuilder content: @escaping (WeftSourcePreview) -> Content
    ) {
        self.asset = asset
        self.limit = limit
        self.isMasked = isMasked
        self.content = content
    }

    private var request: WeftSourceExcerptRequest? {
        guard !isMasked, asset.kind == .file, asset.sourceAvailability != .missingExternalFile,
              case let .externalReference(bookmark, path) = asset.payloadLocation,
              path.hasPrefix("/") else { return nil }
        return WeftSourceExcerptRequest(bookmark: bookmark, path: path, updatedAt: asset.updatedAt)
    }

    public var body: some View {
        let request = request
        let preview = request != nil && request == loaded?.0 ? loaded?.1 : nil
        content(preview ?? .source(isMasked ? nil : asset.readableText))
            .task(id: request) {
                guard let request else {
                    loaded = nil
                    return
                }
                guard loaded?.0 != request else { return }
                let byteLimit = limit
                let preview = await Task.detached(priority: .utility) { () -> WeftSourcePreview in
                    guard let rawURL = ExternalAssetHelpers.resolveExternalURL(
                        bookmarkData: request.bookmark, lastKnownPath: request.path
                    ),
                    case .success(let resolvedURL) = PathSafetyGuard.validateIncomingFileURL(rawURL) else {
                        return .source(nil)
                    }
                    let ext = (request.path as NSString).pathExtension.lowercased()
                    if ["ts", "mts"].contains(ext), SourceFileReader.isMPEGTransportStream(at: resolvedURL) {
                        return .media
                    }
                    return .source(SourceFileReader.readUTF8(at: resolvedURL, byteLimit: byteLimit, allowPrefix: true))
                }.value
                guard !Task.isCancelled else { return }
                loaded = (request, preview)
            }
    }
}
