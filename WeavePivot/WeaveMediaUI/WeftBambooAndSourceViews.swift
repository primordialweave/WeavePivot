import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

/// Slats and woven edges shared by the card, inspector, and independent source window.
public struct WeftBambooBacking: View {
    @Environment(\.colorScheme) private var colorScheme

    public let reduceTransparency: Bool
    public var slatCount = 5
    public var showsCords = true

    public init(reduceTransparency: Bool, slatCount: Int = 5, showsCords: Bool = true) {
        self.reduceTransparency = reduceTransparency
        self.slatCount = slatCount
        self.showsCords = showsCords
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let highlight = isDark ? Color(red: 0.125, green: 0.215, blue: 0.188) : Color(red: 0.945, green: 0.974, blue: 0.955)
        let shadow = isDark ? Color(red: 0.068, green: 0.132, blue: 0.116) : Color(red: 0.855, green: 0.918, blue: 0.884)
        let groove = isDark ? Color(red: 0.045, green: 0.076, blue: 0.068) : Color(red: 0.72, green: 0.83, blue: 0.78)
        HStack(spacing: 0) {
            ForEach(0..<slatCount, id: \.self) { index in
                if reduceTransparency {
                    index.isMultiple(of: 2) ? highlight : shadow
                } else {
                    LinearGradient(
                        colors: [shadow, highlight, highlight, shadow],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                }
                if index < slatCount - 1 {
                    Rectangle().fill(groove).frame(width: 0.8)
                }
            }
        }
        .overlay {
            if showsCords {
                let gold = Self.cordColor(isDark: isDark)
                VStack(spacing: 0) {
                    cord(gold)
                    Spacer(minLength: 0)
                    cord(gold)
                }
                .padding(.vertical, 9)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    public static func cordColor(isDark: Bool) -> Color {
        isDark ? Color(red: 0.59, green: 0.49, blue: 0.30) : Color(red: 0.69, green: 0.59, blue: 0.37)
    }

    public static func wellColor(isDark: Bool, opaque: Bool) -> Color {
        if opaque {
            return isDark ? Color(red: 0.058, green: 0.098, blue: 0.087) : Color(red: 0.97, green: 0.985, blue: 0.975)
        }
        return isDark ? Color.black.opacity(0.32) : Color.white.opacity(0.64)
    }

    private func cord(_ color: Color) -> some View {
        ZStack {
            Rectangle().fill(color.opacity(0.72)).frame(height: 1.2)
            HStack(spacing: 0) {
                ForEach(0..<slatCount, id: \.self) { index in
                    Spacer(minLength: 0)
                    if index < slatCount - 1 {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(color)
                            .frame(width: 4.5, height: 2.6)
                    }
                }
            }
        }
    }
}

public struct WeftBambooLanguageSeal: View {
    @Environment(\.colorScheme) private var colorScheme

    public let tag: String
    public var fontSize: CGFloat = 8

    public init(tag: String, fontSize: CGFloat = 8) {
        self.tag = tag
        self.fontSize = fontSize
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let shape = RoundedRectangle(cornerRadius: 3.5)
        Text(tag)
            .font(.system(size: fontSize, weight: .bold, design: .monospaced))
            .foregroundStyle(isDark ? Color(red: 0.96, green: 0.85, blue: 0.62) : Color(red: 0.14, green: 0.36, blue: 0.28))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(shape.fill(isDark ? Color(red: 0.06, green: 0.12, blue: 0.11) : Color(red: 0.98, green: 0.99, blue: 0.98)))
            .overlay { shape.strokeBorder(WeftBambooBacking.cordColor(isDark: isDark), lineWidth: 0.65) }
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
