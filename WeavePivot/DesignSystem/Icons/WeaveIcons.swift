import AppKit
import SwiftUI

/// 30 semantic SF Symbols mappings from `design/sources/batch01/icon-mapping.json` (AST-SYM-01).
public enum WeaveSystemIcon: String, CaseIterable, Sendable {
    // Clipboard (6)
    case clipboardHistory = "clipboard-history"
    case clipboardCopy = "clipboard-copy"
    case clipboardPaste = "clipboard-paste"
    case clipboardSearch = "clipboard-search"
    case clipboardPin = "clipboard-pin"
    case clipboardClear = "clipboard-clear"

    // Capture (6)
    case captureStart = "capture-start"
    case captureRegion = "capture-region"
    case captureWindow = "capture-window"
    case capturePreview = "capture-preview"
    case captureAnnotate = "capture-annotate"
    case captureExtractText = "capture-extract-text"

    // Archive (5)
    case archiveBrowse = "archive-browse"
    case archiveCompress = "archive-compress"
    case archiveExtract = "archive-extract"
    case archiveDestination = "archive-destination"
    case archiveEncrypted = "archive-encrypted"

    // File (6)
    case fileOpen = "file-open"
    case fileFolder = "file-folder"
    case fileImport = "file-import"
    case fileExport = "file-export"
    case fileReveal = "file-reveal"
    case fileLink = "file-link"

    // Flow (7)
    case flowStart = "flow-start"
    case flowPause = "flow-pause"
    case flowStop = "flow-stop"
    case flowRepeat = "flow-repeat"
    case flowAddStep = "flow-add-step"
    case flowSuccess = "flow-success"
    case flowFailure = "flow-failure"

    public var preferredSymbolName: String {
        switch self {
        case .clipboardHistory: "clock.arrow.circlepath"
        case .clipboardCopy: "doc.on.doc"
        case .clipboardPaste: "doc.on.clipboard"
        case .clipboardSearch: "magnifyingglass"
        case .clipboardPin: "pin"
        case .clipboardClear: "trash"
        case .captureStart: "camera"
        case .captureRegion: "viewfinder"
        case .captureWindow: "macwindow"
        case .capturePreview: "eye"
        case .captureAnnotate: "pencil.tip"
        case .captureExtractText: "text.viewfinder"
        case .archiveBrowse: "archivebox"
        case .archiveCompress: "doc.zipper"
        case .archiveExtract: "arrow.down.to.line"
        case .archiveDestination: "folder"
        case .archiveEncrypted: "lock"
        case .fileOpen: "doc"
        case .fileFolder: "folder"
        case .fileImport: "square.and.arrow.down"
        case .fileExport: "square.and.arrow.up"
        case .fileReveal: "arrow.up.right.square"
        case .fileLink: "link"
        case .flowStart: "play.fill"
        case .flowPause: "pause.fill"
        case .flowStop: "stop.fill"
        case .flowRepeat: "arrow.clockwise"
        case .flowAddStep: "plus.circle"
        case .flowSuccess: "checkmark.circle"
        case .flowFailure: "exclamationmark.triangle"
        }
    }

    public var fallbackSymbolName: String {
        switch self {
        case .clipboardHistory: "clock"
        case .clipboardCopy: "doc"
        case .clipboardPaste: "doc"
        case .clipboardSearch: "list.bullet"
        case .clipboardPin: "star"
        case .clipboardClear: "minus.circle"
        case .captureStart: "photo"
        case .captureRegion: "crop"
        case .captureWindow: "rectangle"
        case .capturePreview: "photo"
        case .captureAnnotate: "pencil"
        case .captureExtractText: "text.alignleft"
        case .archiveBrowse: "folder"
        case .archiveCompress: "archivebox"
        case .archiveExtract: "arrow.down"
        case .archiveDestination: "doc"
        case .archiveEncrypted: "exclamationmark.circle"
        case .fileOpen: "doc"
        case .fileFolder: "doc"
        case .fileImport: "arrow.down"
        case .fileExport: "arrow.up"
        case .fileReveal: "folder"
        case .fileLink: "doc"
        case .flowStart: "play"
        case .flowPause: "pause"
        case .flowStop: "stop"
        case .flowRepeat: "arrow.right"
        case .flowAddStep: "plus"
        case .flowSuccess: "checkmark"
        case .flowFailure: "exclamationmark.circle"
        }
    }

    public var secondaryFallbackSymbolName: String { "circle" }
}

/// 8 custom template feature icons from `design/sources/batch01/icon-mapping.json` (AST-ICON-02).
/// Falls back cleanly to a verified system symbol when the asset catalog has not been bundled yet.
public enum WeaveFeatureIcon: String, CaseIterable, Sendable {
    case islandHub = "island-hub"
    case weaveDesk = "weave-desk"
    case weaveFlow = "weave-flow"
    case quickCollect = "quick-collect"
    case captureToDesk = "capture-to-desk"
    case clipboardToFlow = "clipboard-to-flow"
    case flowPresets = "flow-presets"
    case flowResults = "flow-results"

    public var assetName: String { "wp-icon-\(rawValue)" }

    public var fallbackSystemName: String {
        switch self {
        case .islandHub: "rectangle"
        case .weaveDesk: "rectangle.split.2x1"
        case .weaveFlow: "arrow.triangle.branch"
        case .quickCollect: "tray.and.arrow.down"
        case .captureToDesk: "viewfinder"
        case .clipboardToFlow: "doc.on.clipboard"
        case .flowPresets: "list.bullet.rectangle"
        case .flowResults: "checkmark.circle"
        }
    }

    public var secondaryFallbackSymbolName: String { "circle" }
}

/// Dual-track icon loader (DESIGN_SYSTEM.md section 6.1).
public enum WeaveIcons {
    public static func systemSymbolExists(_ name: String) -> Bool {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    }

    /// Pure resolution chain: preferred -> fallback -> secondaryFallback.
    public static func resolveSystemSymbolName(
        preferred: String,
        fallback: String,
        secondaryFallback: String = "circle",
        exists: (String) -> Bool = systemSymbolExists
    ) -> String {
        for candidate in [preferred, fallback, secondaryFallback] where exists(candidate) {
            return candidate
        }
        return secondaryFallback
    }

    public static func resolveSystemSymbolName(
        for icon: WeaveSystemIcon,
        exists: (String) -> Bool = systemSymbolExists
    ) -> String {
        resolveSystemSymbolName(
            preferred: icon.preferredSymbolName,
            fallback: icon.fallbackSymbolName,
            secondaryFallback: icon.secondaryFallbackSymbolName,
            exists: exists
        )
    }

    public static func systemNSImage(
        _ preferred: String,
        fallback: String,
        secondaryFallback: String = "circle",
        accessibilityDescription: String? = nil
    ) -> NSImage? {
        let resolved = resolveSystemSymbolName(
            preferred: preferred,
            fallback: fallback,
            secondaryFallback: secondaryFallback
        )
        guard let image = NSImage(
            systemSymbolName: resolved,
            accessibilityDescription: accessibilityDescription
        ) else {
            return nil
        }
        image.isTemplate = true
        return image
    }

    public static func systemNSImage(
        _ icon: WeaveSystemIcon,
        accessibilityDescription: String? = nil
    ) -> NSImage? {
        systemNSImage(
            icon.preferredSymbolName,
            fallback: icon.fallbackSymbolName,
            secondaryFallback: icon.secondaryFallbackSymbolName,
            accessibilityDescription: accessibilityDescription
        )
    }

    public static func system(
        _ preferred: String,
        fallback: String,
        accessibilityDescription: String? = nil
    ) -> Image {
        if let image = systemNSImage(
            preferred,
            fallback: fallback,
            accessibilityDescription: accessibilityDescription
        ) {
            return Image(nsImage: image).renderingMode(.template)
        }
        return Image(systemName: "circle")
    }

    public static func system(
        _ icon: WeaveSystemIcon,
        accessibilityDescription: String? = nil
    ) -> Image {
        system(
            icon.preferredSymbolName,
            fallback: icon.fallbackSymbolName,
            accessibilityDescription: accessibilityDescription
        )
    }

    /// Loads a custom template asset from `bundle`, falling back to a verified SF Symbol
    /// when the asset catalog is not yet bundled in the target.
    public static func featureNSImage(
        _ icon: WeaveFeatureIcon,
        bundle: Bundle = .main,
        accessibilityDescription: String? = nil
    ) -> NSImage? {
        if let custom = bundle.image(forResource: NSImage.Name(icon.assetName)) {
            custom.isTemplate = true
            custom.accessibilityDescription = accessibilityDescription
            return custom
        }
        return systemNSImage(
            icon.fallbackSystemName,
            fallback: icon.secondaryFallbackSymbolName,
            accessibilityDescription: accessibilityDescription
        )
    }

    public static func feature(
        _ icon: WeaveFeatureIcon,
        bundle: Bundle = .main,
        accessibilityDescription: String? = nil
    ) -> Image {
        if let image = featureNSImage(
            icon,
            bundle: bundle,
            accessibilityDescription: accessibilityDescription
        ) {
            return Image(nsImage: image).renderingMode(.template)
        }
        return Image(systemName: icon.secondaryFallbackSymbolName)
    }
}
