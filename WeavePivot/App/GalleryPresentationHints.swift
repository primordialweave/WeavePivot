import SwiftUI

/// Shared size, ordering and accessibility anchors for the three presentation catalog pages.
struct GalleryPresentationCard<Content: View>: View {
    let key: String
    let text: (String) -> String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            JadeSectionHeader(text("gallery.present." + key), showsRule: true)
                .accessibilityIdentifier("gallery.present." + key)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.card, radius: 16)
    }
}

/// Keep each example in the same view identity while windows move between one and two columns.
struct GalleryPresentationPair: Layout {
    let spacing: CGFloat = 14
    let minimumColumnWidth: CGFloat = 310

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? minimumColumnWidth
        let sideBySide = width >= 2 * minimumColumnWidth + spacing
        let columnWidth = sideBySide ? (width - spacing) / 2 : width
        let heights = subviews.map { $0.sizeThatFits(.init(width: columnWidth, height: nil)).height }
        let height = sideBySide ? heights.max() ?? 0 : heights.reduce(0, +) + spacing * CGFloat(max(0, heights.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sideBySide = bounds.width >= 2 * minimumColumnWidth + spacing
        let width = sideBySide ? (bounds.width - spacing) / 2 : bounds.width
        let childSize = ProposedViewSize(width: width, height: nil)
        var origin = bounds.origin
        for view in subviews {
            view.place(at: origin, anchor: .topLeading, proposal: childSize)
            if sideBySide { origin.x += width + spacing }
            else { origin.y += view.sizeThatFits(childSize).height + spacing }
        }
    }
}

struct GalleryHintsView: View {
    let text: (String) -> String
    @State private var pinned = false
    @State private var sampleName = ""
    @State private var pattern = "[0-9"
    @State private var savedPattern: String?
    @State private var focusRequest = 0

    private func t(_ suffix: String) -> String { text("gallery.present." + suffix) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GalleryPresentationPair {
                GalleryPresentationCard(key: "hint.tooltip", text: text) {
                    let title = t(pinned ? "unpin" : "pin")
                    JadeIconButton(icon: pinned ? .pinFilled : .pin, title: title, selected: pinned, size: 36) {
                        pinned.toggle()
                    }
                    .help(title)
                    .accessibilityHint(t("pinHint"))
                    .accessibilityIdentifier("gallery.present.pin")
                }
                GalleryPresentationCard(key: "hint.help", text: text) {
                    HStack {
                        Text(t("memoryMode")).font(JadeTypography.label)
                        JadeHelpPopover(title: t("memoryHelp"), explanation: t("memoryExplanation"), closeTitle: t("close"))
                    }
                }
            }
            GalleryPresentationPair {
                GalleryPresentationCard(key: "hint.format", text: text) {
                    JadeFoundationEditor(title: t("outputName"), value: $sampleName,
                                         placeholder: "Weave-2026", help: t("nameHint"))
                }
                GalleryPresentationCard(key: "hint.validation", text: text) {
                    JadeFoundationEditor(title: t("pattern"), value: $pattern, placeholder: "[0-9]+",
                                         help: t("regexHint"), focusRequest: focusRequest,
                                         validate: validate, onSubmit: save)
                    HStack {
                        JadePill(t("save"), icon: .check, emphasis: .soft, height: 32, action: save)
                        if savedPattern == pattern {
                            JadeTagPill(title: t("saved"), icon: .check)
                        }
                    }
                }
            }
        }
    }

    private func validate(_ value: String) -> String? {
        if value.isEmpty { return t("patternRequired") }
        do {
            _ = try NSRegularExpression(pattern: value)
            return nil
        } catch {
            return t(value.contains("[") && !value.contains("]") ? "missingBracket" : "invalidPattern")
        }
    }

    private func save() {
        guard !JadeFoundationEditor.hasMarkedText else { return }
        if validate(pattern) != nil { focusRequest += 1 } else { savedPattern = pattern }
    }
}
