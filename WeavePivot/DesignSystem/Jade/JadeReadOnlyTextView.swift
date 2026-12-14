import AppKit
import SwiftUI

/// Immutable wrapper transferring a pre-rendered `NSAttributedString` from background builders to `JadeReadOnlyTextView`.
public struct JadeSendableAttributedText: @unchecked Sendable {
    public let value: NSAttributedString

    public init(value: NSAttributedString) {
        self.value = value
    }
}

/// Shared read-only selectable text viewport styled with `JadeOverlayScroller` and selection preservation.
public struct JadeReadOnlyTextView: NSViewRepresentable {
    public struct Presentation: Equatable, Sendable {
        public let documentID: UUID
        public let fontSize: CGFloat
        public let isDark: Bool
        public let highContrast: Bool

        public init(documentID: UUID, fontSize: CGFloat, isDark: Bool, highContrast: Bool) {
            self.documentID = documentID
            self.fontSize = fontSize
            self.isDark = isDark
            self.highContrast = highContrast
        }
    }

    public let presentation: Presentation
    public let attributedText: JadeSendableAttributedText
    public let accessibilityIdentifier: String

    public init(
        presentation: Presentation,
        attributedText: JadeSendableAttributedText,
        accessibilityIdentifier: String = "jade.readonly.text"
    ) {
        self.presentation = presentation
        self.attributedText = attributedText
        self.accessibilityIdentifier = accessibilityIdentifier
    }

    public final class Coordinator {
        var presentation: Presentation?
    }

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.verticalScroller = JadeOverlayScroller()
        scrollView.horizontalScroller = JadeOverlayScroller()
        scrollView.autohidesScrollers = true
        if let textView = scrollView.documentView as? NSTextView {
            textView.drawsBackground = false
            textView.isEditable = false
            textView.isSelectable = true
            textView.isRichText = false
            textView.isAutomaticLinkDetectionEnabled = false
            textView.textContainerInset = NSSize(width: 20, height: 16)
            textView.setAccessibilityIdentifier(accessibilityIdentifier)
        }
        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard context.coordinator.presentation != presentation,
              let textView = scrollView.documentView as? NSTextView,
              let storage = textView.textStorage else { return }

        let previous = context.coordinator.presentation
        let selection = textView.selectedRanges
        let sameDocument = previous?.documentID == presentation.documentID

        storage.beginEditing()
        storage.setAttributedString(attributedText.value)
        storage.endEditing()

        if sameDocument {
            let maxLength = storage.length
            let clamped = selection.compactMap { rangeValue -> NSValue? in
                let range = rangeValue.rangeValue
                let loc = min(max(0, range.location), maxLength)
                let len = min(max(0, range.length), maxLength - loc)
                return NSValue(range: NSRange(location: loc, length: len))
            }
            if !clamped.isEmpty {
                textView.selectedRanges = clamped
            }
        }
        context.coordinator.presentation = presentation
    }
}
