import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

public struct JadeBusyAction: View {
    public let title: String
    public let icon: JadeIconName
    public let isBusy: Bool
    public let action: () -> Void

    public init(title: String, icon: JadeIconName, isBusy: Bool, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.isBusy = isBusy
        self.action = action
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accent
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    public var body: some View {
        let fg: Color = surfacePalette == .obsidianGold
            ? JadeObsidianSculptedSurface<Capsule>.foregroundColor(for: .prominent, tint: accent)
            : accent.resolvedSpec(for: colorScheme).foreground
        Button {
            guard !isBusy else { return }
            action()
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    if isBusy {
                        JadeSpinner(size: 15, lineWidth: 1.9, tint: fg)
                    } else {
                        JadeIcon(name: icon, size: 17, style: .engraved, monochromeColor: fg)
                    }
                }.frame(width: 18, height: 18).accessibilityHidden(true)
                Text(title).font(JadeTypography.controlCompact)
            }
            .padding(.horizontal, 14).frame(height: 34)
            .foregroundStyle(fg)
            .background { JadeGemSurface(shape: Capsule()) }.contentShape(Capsule())
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .disabled(isBusy)
        .accessibilityLabel(title)
    }
}

public struct JadeCommandMenu: View {
    public let title: String
    public var optionsLabel = ""
    public var icon: JadeIconName?
    public var material: JadeMaterial = .muttonFatWhite
    public var height: CGFloat = 34
    public var fullWidth = false
    public var iconOnly = false
    public var useSemanticIconMaterial = false
    public var primary: (() -> Void)?
    public var entries: @MainActor () -> [JadeMenuEntry]

    @State private var token = UUID()
    @State private var isHovered = false
    @State private var isPrimaryHovered = false
    @State private var isMenuOpen = false
    @State private var anchorView: NSView?
    @FocusState private var primaryFocused: Bool
    @FocusState private var triggerFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accent
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        title: String,
        optionsLabel: String = "",
        icon: JadeIconName? = nil,
        material: JadeMaterial = .muttonFatWhite,
        height: CGFloat = 34,
        fullWidth: Bool = false,
        iconOnly: Bool = false,
        useSemanticIconMaterial: Bool = false,
        primary: (() -> Void)? = nil,
        @JadeMenuBuilder entries: @escaping @MainActor () -> [JadeMenuEntry]
    ) {
        self.title = title
        self.optionsLabel = optionsLabel
        self.icon = icon
        self.material = material
        self.height = height
        self.fullWidth = fullWidth
        self.iconOnly = iconOnly
        self.useSemanticIconMaterial = useSemanticIconMaterial
        self.primary = primary
        self.entries = entries
    }

    public var body: some View {
        let isPrimaryFocused = primaryFocused
        let isTriggerFocused = triggerFocused
        let needsProbe = isHovered || isPrimaryHovered || isTriggerFocused || isMenuOpen
        let isObsidian = surfacePalette == .obsidianGold
        let softSpec = isObsidian
            ? JadeObsidianPalette.softGoldObsidianSpec
            : accent.resolvedSoftSelectionSpec(for: colorScheme)
        let surfaceSpec: JadeMaterial.OpticalSpec = {
            if isObsidian {
                if material == .celadonJade { return JadeObsidianPalette.softGoldObsidianSpec }
                if material == .muttonFatWhite || material == .obsidianGold {
                    return (isHovered || isPrimaryHovered || isMenuOpen)
                        ? JadeObsidianPalette.regularObsidianHoverSpec
                        : JadeObsidianPalette.regularObsidianSpec
                }
                return material.resolvedSpec(for: .dark)
            }
            return material == .celadonJade
                ? softSpec
                : material.resolvedSpec(for: colorScheme)
        }()
        let foreground = surfaceSpec.foreground

        HStack(spacing: 0) {
            if let primary {
                Button(action: primary) {
                    HStack(spacing: 6) {
                        if let icon {
                            JadeIcon(name: icon, size: 16.5, style: .duoJade, active: isPrimaryHovered)
                        }
                        Text(title)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 10)
                    .frame(minHeight: height)
                    .background {
                        if isPrimaryHovered {
                            UnevenRoundedRectangle(
                                topLeadingRadius: height / 2,
                                bottomLeadingRadius: height / 2,
                                bottomTrailingRadius: 0,
                                topTrailingRadius: 0,
                                style: .continuous
                            )
                            .fill(softSpec.body.opacity(0.22))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($primaryFocused)
                .jadeFocusRing(
                    isPrimaryFocused,
                    in: UnevenRoundedRectangle(
                        topLeadingRadius: height / 2,
                        bottomLeadingRadius: height / 2,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 0,
                        style: .continuous
                    ),
                    outset: 1
                )
                .onHover { JadeScrollActivity.shared.applyHover($0, to: &isPrimaryHovered) }

                Rectangle()
                    .fill(foreground.opacity(0.18))
                    .frame(width: 1, height: max(14, height * 0.48))
            }

            Button {
                toggleMenu()
            } label: {
                if iconOnly {
                    JadeIcon(
                        name: icon ?? .more,
                        size: min(19, max(14.5, height * 0.68)),
                        style: .duoJade,
                        material: useSemanticIconMaterial ? nil : material,
                        useSemanticMaterial: useSemanticIconMaterial,
                        active: isHovered || isMenuOpen
                    )
                        .frame(width: height, height: height)
                        .contentShape(Rectangle())
                } else {
                    HStack(spacing: fullWidth && primary == nil ? 4.5 : 5.5) {
                        if primary == nil {
                            if let icon {
                                JadeIcon(
                                    name: icon,
                                    size: min(16.5, max(13.5, height * 0.62)),
                                    style: .duoJade,
                                    useSemanticMaterial: useSemanticIconMaterial,
                                    active: isHovered || isMenuOpen
                                )
                            }
                            Text(title)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                                .fixedSize(horizontal: !fullWidth, vertical: false)
                            if fullWidth {
                                Spacer(minLength: 2)
                            }
                        }
                        JadeIcon(
                            name: .chevronDown,
                            size: min(11.5, max(9.5, height * 0.42)),
                            style: .engraved,
                            monochromeColor: foreground.opacity(0.86)
                        )
                        .rotationEffect(.degrees(isMenuOpen ? 180 : 0))
                        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isMenuOpen)
                    }
                    .padding(.horizontal, primary == nil ? (height <= 26 ? 8 : (fullWidth ? 9 : 12)) : 10)
                    .frame(maxWidth: fullWidth && primary == nil ? .infinity : nil, minHeight: height)
                    .background {
                        if isHovered || isMenuOpen {
                            if primary != nil {
                                UnevenRoundedRectangle(
                                    topLeadingRadius: 0,
                                    bottomLeadingRadius: 0,
                                    bottomTrailingRadius: height / 2,
                                    topTrailingRadius: height / 2,
                                    style: .continuous
                                )
                                .fill(softSpec.body.opacity(isMenuOpen ? 0.30 : 0.20))
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            .focused($triggerFocused)
            .jadeFocusRing(
                isTriggerFocused,
                in: Capsule(),
                outset: 1.5
            )
            .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
            .jadeTooltip(iconOnly ? title : (primary != nil ? optionsLabel : ""), icon: iconOnly ? icon : .chevronDown)
            .accessibilityLabel(primary == nil ? title : (optionsLabel.isEmpty ? title : optionsLabel))
        }
        .font(JadeTypography.controlCompact)
        .foregroundStyle(foreground)
        .frame(maxWidth: fullWidth ? .infinity : nil)
        .background {
            if !iconOnly {
                JadeStoneSurface(
                    shape: Capsule(),
                    spec: surfaceSpec,
                    hovered: isHovered || isPrimaryHovered || isMenuOpen,
                    elevation: isMenuOpen ? 0.92 : 0.78
                )
            }
        }
        .overlay {
            if isMenuOpen && !iconOnly {
                Capsule()
                    .strokeBorder(accent.spec.body.opacity(0.42), lineWidth: 1.1)
                    .allowsHitTesting(false)
            }
        }
        .background {
            if needsProbe {
                JadeMenuAnchorProbe { view in
                    anchorView = view
                    if isMenuOpen && !JadeMenuPresenter.shared.isShowing(token: token) {
                        present(from: view)
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .onChange(of: needsProbe) { _, active in
            if !active {
                anchorView = nil
            }
        }
        .onDisappear {
            if JadeMenuPresenter.shared.isShowing(token: token) {
                JadeMenuPresenter.shared.dismiss()
            }
            anchorView = nil
            isMenuOpen = false
        }
    }

    private func toggleMenu() {
        if JadeMenuPresenter.shared.isShowing(token: token) {
            JadeMenuPresenter.shared.dismiss()
            isMenuOpen = false
            return
        }
        isMenuOpen = true
        if let anchorView, anchorView.window != nil {
            present(from: anchorView)
        } else {
            anchorView = nil
        }
    }

    private func present(from view: NSView) {
        let items = entries()
        guard !items.isEmpty else {
            isMenuOpen = false
            return
        }
        JadeMenuPresenter.shared.presentDropdown(
            token: token,
            from: view,
            entries: items,
            accentMaterial: accent,
            surfacePalette: surfacePalette
        ) {
            isMenuOpen = false
        }
    }
}

public struct JadeInlineAction: View {
    public let title: String
    public var destination: String?
    public let action: () -> Void

    public init(title: String, destination: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.destination = destination
        self.action = action
    }

    @FocusState private var focused: Bool
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @State private var isHovered = false

    public var body: some View {
        let isFocused = focused
        let isObsidian = surfacePalette == .obsidianGold
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(JadeTypography.controlCompact)
                    .underline()
                if destination != nil {
                    JadeIcon(name: .openExternal, size: 15, style: .duoJade, active: isHovered)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background {
                if isHovered {
                    Capsule().fill(isObsidian ? JadeObsidianPalette.goldWash : JadePalette.celadonMist.opacity(0.72))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isObsidian ? JadeObsidianPalette.champagneBright : JadePalette.deep)
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .focused($focused)
        .jadeFocusRing(isFocused, in: Capsule(), outset: 1.5)
        .accessibilityHint(destination ?? "")
        .jadeTooltip(destination ?? title, icon: destination != nil ? .openExternal : nil)
    }
}

public struct JadeFormGroup<Content: View>: View {
    public let title: String
    @ViewBuilder public var content: () -> Content

    public init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            JadeSectionHeader(title, showsRule: true).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 8) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(13).jadeSurface(.card, radius: 15)
        }
    }
}

public struct JadeAdaptiveFormRow<Control: View>: View {
    public let title: String
    public var labelWidth: CGFloat = 114
    public var compact = false
    @ViewBuilder public var control: () -> Control

    public init(
        title: String,
        labelWidth: CGFloat = 114,
        compact: Bool = false,
        @ViewBuilder control: @escaping () -> Control
    ) {
        self.title = title
        self.labelWidth = labelWidth
        self.compact = compact
        self.control = control
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            if !compact {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(title).font(JadeTypography.captionMedium).frame(width: labelWidth, alignment: .leading)
                    control().frame(minWidth: 155, maxWidth: .infinity, alignment: .leading)
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(JadeTypography.captionMedium)
                control()
            }
        }
    }
}

/// Single-instantiation adaptive two-column `Layout` that places two children side-by-side
/// when available width reaches `breakpoint` and stacks them vertically below `breakpoint`.
///
/// Unlike `ViewThatFits(in: .horizontal)`, this layout instantiates each child subtree exactly
/// once — eliminating 2× view construction, icon rendering, and control layout on dense pages.
public struct JadeAdaptiveTwoColumnLayout: Layout {
    public var breakpoint: CGFloat
    public var leadingWidth: CGFloat?
    public var horizontalSpacing: CGFloat
    public var verticalSpacing: CGFloat
    public var verticalAlignment: VerticalAlignment
    public var trailingAlignedWhenSideBySide: Bool

    public init(
        breakpoint: CGFloat = 580,
        leadingWidth: CGFloat? = nil,
        horizontalSpacing: CGFloat = 14,
        verticalSpacing: CGFloat = 12,
        verticalAlignment: VerticalAlignment = .top,
        trailingAlignedWhenSideBySide: Bool = false
    ) {
        self.breakpoint = breakpoint
        self.leadingWidth = leadingWidth
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
        self.verticalAlignment = verticalAlignment
        self.trailingAlignedWhenSideBySide = trailingAlignedWhenSideBySide
    }

    public func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let availableWidth = proposal.width ?? breakpoint
        if subviews.count == 2, availableWidth >= breakpoint {
            let leading = subviews[0]
            let trailing = subviews[1]
            let leadSize: CGSize
            let trailSize: CGSize
            if let fixedLead = leadingWidth {
                let clampedLead = min(fixedLead, availableWidth)
                leadSize = leading.sizeThatFits(ProposedViewSize(width: clampedLead, height: nil))
                let rem = max(0, availableWidth - clampedLead - horizontalSpacing)
                trailSize = trailing.sizeThatFits(ProposedViewSize(width: rem, height: nil))
                return CGSize(
                    width: proposal.width ?? (clampedLead + horizontalSpacing + trailSize.width),
                    height: max(leadSize.height, trailSize.height)
                )
            } else {
                let naturalTrail = trailing.sizeThatFits(.unspecified)
                let remLead = max(0, availableWidth - naturalTrail.width - horizontalSpacing)
                leadSize = leading.sizeThatFits(ProposedViewSize(width: remLead, height: nil))
                let remTrail = max(0, availableWidth - leadSize.width - horizontalSpacing)
                trailSize = trailing.sizeThatFits(ProposedViewSize(width: remTrail, height: nil))
                return CGSize(
                    width: proposal.width ?? (leadSize.width + horizontalSpacing + trailSize.width),
                    height: max(leadSize.height, trailSize.height)
                )
            }
        }

        var totalHeight: CGFloat = 0
        var maxWidth: CGFloat = 0
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
            totalHeight += size.height
            if index > 0 { totalHeight += verticalSpacing }
            maxWidth = max(maxWidth, size.width)
        }
        return CGSize(width: proposal.width ?? maxWidth, height: totalHeight)
    }

    public func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard !subviews.isEmpty else { return }
        if subviews.count == 2, bounds.width >= breakpoint {
            let leading = subviews[0]
            let trailing = subviews[1]
            let leadWidth: CGFloat
            let leadSize: CGSize
            let trailProposalWidth: CGFloat
            let trailSize: CGSize

            if let fixedLead = leadingWidth {
                leadWidth = min(fixedLead, bounds.width)
                leadSize = leading.sizeThatFits(ProposedViewSize(width: leadWidth, height: nil))
                trailProposalWidth = max(0, bounds.width - leadWidth - horizontalSpacing)
                trailSize = trailing.sizeThatFits(ProposedViewSize(width: trailProposalWidth, height: nil))
            } else {
                let naturalTrail = trailing.sizeThatFits(.unspecified)
                let remLead = max(0, bounds.width - naturalTrail.width - horizontalSpacing)
                leadSize = leading.sizeThatFits(ProposedViewSize(width: remLead, height: nil))
                leadWidth = leadSize.width
                trailProposalWidth = max(0, bounds.width - leadWidth - horizontalSpacing)
                trailSize = trailing.sizeThatFits(ProposedViewSize(width: trailProposalWidth, height: nil))
            }

            let rowHeight = max(leadSize.height, trailSize.height)
            let leadY: CGFloat
            let trailY: CGFloat
            switch verticalAlignment {
            case .center:
                leadY = bounds.minY + (rowHeight - leadSize.height) / 2
                trailY = bounds.minY + (rowHeight - trailSize.height) / 2
            case .bottom:
                leadY = bounds.minY + (rowHeight - leadSize.height)
                trailY = bounds.minY + (rowHeight - trailSize.height)
            default:
                leadY = bounds.minY
                trailY = bounds.minY
            }

            leading.place(
                at: CGPoint(x: bounds.minX, y: leadY),
                proposal: ProposedViewSize(width: leadWidth, height: leadSize.height)
            )
            let trailX: CGFloat
            let finalTrailWidth: CGFloat
            if trailingAlignedWhenSideBySide {
                finalTrailWidth = min(trailSize.width, trailProposalWidth)
                trailX = bounds.maxX - finalTrailWidth
            } else {
                trailX = bounds.minX + leadWidth + horizontalSpacing
                finalTrailWidth = trailProposalWidth
            }
            trailing.place(
                at: CGPoint(x: trailX, y: trailY),
                proposal: ProposedViewSize(width: finalTrailWidth, height: trailSize.height)
            )
            return
        }

        var y = bounds.minY
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            subview.place(
                at: CGPoint(x: bounds.minX, y: y),
                proposal: ProposedViewSize(width: bounds.width, height: size.height)
            )
            y += size.height + verticalSpacing
        }
    }
}

public struct JadeCompactDisclosure<Content: View>: View {
    public let title: String
    @Binding public var expanded: Bool
    public let expandedLabel: String
    public let collapsedLabel: String
    @ViewBuilder public var content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        title: String,
        expanded: Binding<Bool>,
        expandedLabel: String,
        collapsedLabel: String,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self._expanded = expanded
        self.expandedLabel = expandedLabel
        self.collapsedLabel = collapsedLabel
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    JadeSectionHeader(title, showsRule: true)
                    JadeIcon(
                        name: .chevronDown,
                        size: 11,
                        style: .engraved,
                        monochromeColor: JadePalette.muted
                    )
                    .rotationEffect(.degrees(expanded ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(JadePressableStyle(scale: 0.99))
            .accessibilityLabel(title)
            .accessibilityValue(expanded ? expandedLabel : collapsedLabel)

            if expanded {
                content()
                    .transition(
                        reduceMotion
                            ? .identity
                            : .asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.985, anchor: .top)),
                                removal: .opacity
                            )
                    )
            }
        }
        .clipped()
    }
}

public struct JadeFoundationDisclosure<Content: View>: View {
    public let title: String
    public var icon: JadeIconName = .sliders
    @Binding public var expanded: Bool
    public let expandedLabel: String
    public let collapsedLabel: String
    @ViewBuilder public var content: () -> Content

    public init(
        title: String,
        icon: JadeIconName = .sliders,
        expanded: Binding<Bool>,
        expandedLabel: String,
        collapsedLabel: String,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.icon = icon
        self._expanded = expanded
        self.expandedLabel = expandedLabel
        self.collapsedLabel = collapsedLabel
        self.content = content
    }
    @FocusState private var headerFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeAccentMaterial) private var accent
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @State private var isHovered = false

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    public var body: some View {
        let isObsidian = surfacePalette == .obsidianGold
        let isDark = isObsidian || colorScheme == .dark
        let isHeaderFocused = headerFocused
        let containerShape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let softSpec = isObsidian
            ? JadeObsidianPalette.softGoldObsidianSpec
            : accent.resolvedSoftSelectionSpec(for: colorScheme)

        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        if isObsidian {
                            JadeObsidianSculptedSurface(
                                shape: RoundedRectangle(cornerRadius: 8.5, style: .continuous),
                                tone: expanded ? .soft : .regular,
                                hovered: isHovered || expanded
                            )
                        } else {
                            JadeStoneSurface(
                                shape: RoundedRectangle(cornerRadius: 8.5, style: .continuous),
                                material: .muttonFatWhite,
                                hovered: isHovered || expanded,
                                elevation: expanded ? 0.78 : 0.45
                            )
                        }
                        JadeIcon(
                            name: icon,
                            size: 16,
                            style: .relief,
                            active: isHovered || expanded
                        )
                    }
                    .frame(width: 28, height: 28)
                    .overlay {
                        if expanded {
                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                .strokeBorder(
                                    (isObsidian ? JadeObsidianPalette.champagne : accent.spec.body).opacity(0.36),
                                    lineWidth: 0.9
                                )
                                .allowsHitTesting(false)
                        }
                    }

                    Text(title)
                        .font(JadeTypography.control)
                        .foregroundStyle(JadePalette.ink(for: surfacePalette))
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(
                                expanded
                                    ? (isObsidian ? JadeObsidianPalette.champagneBright : accent.spec.body)
                                    : JadePalette.muted(for: surfacePalette).opacity(0.65)
                            )
                            .frame(width: 5.5, height: 5.5)
                        Text(expanded ? expandedLabel : collapsedLabel)
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(expanded ? softSpec.foreground : JadePalette.secondaryInk(for: surfacePalette))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 3.5)
                    .background {
                        if isObsidian {
                            JadeObsidianSculptedSurface(shape: Capsule(), tone: expanded ? .soft : .regular, elevation: 0.55)
                        } else {
                            Capsule()
                                .fill(
                                    expanded
                                        ? softSpec.body.opacity(flat ? 0.28 : 0.34)
                                        : JadePalette.milky.opacity(flat ? 1 : 0.85)
                                )
                                .overlay {
                                    Capsule()
                                        .strokeBorder(
                                            expanded
                                                ? accent.spec.body.opacity(0.28)
                                                : JadePalette.deep.opacity(0.12),
                                            lineWidth: 0.7
                                        )
                                }
                        }
                    }

                    ZStack {
                        if isObsidian {
                            JadeObsidianSculptedSurface(
                                shape: Circle(),
                                tone: expanded ? .soft : .regular,
                                hovered: isHovered,
                                elevation: 0.55
                            )
                        } else {
                            JadeStoneSurface(
                                shape: Circle(),
                                material: expanded ? .celadonJade : .muttonFatWhite,
                                hovered: isHovered,
                                elevation: 0.42
                            )
                        }
                        JadeIcon(
                            name: .chevronDown,
                            size: 11,
                            style: .engraved,
                            monochromeColor: expanded
                                ? softSpec.foreground
                                : (isObsidian ? JadeObsidianPalette.champagne : JadePalette.deep)
                        )
                        .rotationEffect(.degrees(expanded ? 0 : -90))
                    }
                    .frame(width: 24, height: 24)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background {
                    if expanded {
                        UnevenRoundedRectangle(
                            topLeadingRadius: 14,
                            bottomLeadingRadius: 0,
                            bottomTrailingRadius: 0,
                            topTrailingRadius: 14,
                            style: .continuous
                        )
                        .fill(
                            LinearGradient(
                                colors: [
                                    softSpec.crown.opacity(flat ? 0.16 : 0.28),
                                    softSpec.body.opacity(flat ? 0.10 : 0.14)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    } else if isHovered {
                        containerShape.fill(isObsidian ? JadeObsidianPalette.warmWashHover : JadePalette.celadonMist.opacity(0.52))
                    }
                }
                .contentShape(containerShape)
            }
            .buttonStyle(.plain)
            .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
            .focused($headerFocused)
            .jadeFocusRing(isHeaderFocused, in: containerShape, outset: 1.5)
            .accessibilityValue(expanded ? expandedLabel : collapsedLabel)

            if expanded {
                JadeDivider(opacity: 0.22)
                    .padding(.horizontal, 12)

                VStack(alignment: .leading, spacing: 8) {
                    content()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .transition(
                    reduceMotion
                        ? .identity
                        : .asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.985, anchor: .top)),
                            removal: .opacity
                        )
                )
            }
        }
        .clipShape(containerShape)
        .background {
            if isObsidian {
                containerShape.fill(
                    LinearGradient(
                        colors: expanded
                            ? [JadeObsidianPalette.controlBody.opacity(0.95), JadeObsidianPalette.tile.opacity(0.96)]
                            : [JadeObsidianPalette.wellBottom.opacity(0.96), JadeObsidianPalette.wellTop.opacity(0.94)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            } else if expanded {
                if flat {
                    containerShape.fill(JadePalette.milky)
                } else {
                    containerShape.fill(
                        LinearGradient(
                            colors: [JadePalette.milky.opacity(0.97), JadePalette.pearl.opacity(0.92)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            } else {
                containerShape
                    .fill(
                        flat
                            ? AnyShapeStyle(JadePalette.milky)
                            : AnyShapeStyle(
                                LinearGradient(
                                    colors: [
                                        JadePalette.recessedWell.opacity(0.66),
                                        JadePalette.milky.opacity(0.78)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    )
            }
        }
        .overlay {
            containerShape.strokeBorder(
                LinearGradient(
                    colors: isObsidian
                        ? (flat
                            ? [JadeObsidianPalette.champagne.opacity(0.42), JadeObsidianPalette.champagne.opacity(0.42)]
                            : (expanded
                                ? [JadeObsidianPalette.champagneBright.opacity(0.44), JadeObsidianPalette.champagne.opacity(0.24), JadeObsidianPalette.burnishedGold.opacity(0.16)]
                                : [JadeObsidianPalette.champagne.opacity(0.22), Color.white.opacity(0.06)]))
                        : (flat
                            ? [JadePalette.deep.opacity(0.45), JadePalette.deep.opacity(0.45)]
                            : (expanded
                                ? [.white.opacity(isDark ? 0.18 : 0.92), accent.spec.body.opacity(0.28), JadePalette.deep.opacity(0.15)]
                                : [.white.opacity(isDark ? 0.14 : 0.75), JadePalette.deep.opacity(0.13)])),
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: flat ? 1.05 : 0.9
            )
            .allowsHitTesting(false)
        }
        .shadow(
            color: (isObsidian ? Color.black : JadePalette.deep).opacity(expanded ? (flat ? 0.16 : 0.24) : 0),
            radius: expanded ? 10 : 0,
            y: expanded ? 4 : 0
        )
        .onChange(of: expanded) { _, open in if !open { headerFocused = true } }
    }
}

public struct JadeSortHeader: View {
    public let title: String
    public let active: Bool
    public let ascending: Bool
    public let ascendingLabel: String
    public let descendingLabel: String
    public let action: () -> Void

    public init(
        title: String,
        active: Bool,
        ascending: Bool,
        ascendingLabel: String,
        descendingLabel: String,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.active = active
        self.ascending = ascending
        self.ascendingLabel = ascendingLabel
        self.descendingLabel = descendingLabel
        self.action = action
    }

    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @State private var isHovered = false

    public var body: some View {
        let isObsidian = surfacePalette == .obsidianGold
        let activeColor = isObsidian ? JadeObsidianPalette.champagneBright : JadePalette.deep
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                if active {
                    JadeIcon(name: .chevronDown, size: 12, style: .engraved, monochromeColor: activeColor)
                        .rotationEffect(.degrees(ascending ? 180 : 0))
                }
            }
            .font(JadeTypography.captionMedium)
            .foregroundStyle(active ? activeColor : JadePalette.secondaryInk(for: surfacePalette))
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background {
                if isHovered {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isObsidian ? JadeObsidianPalette.warmWashHover : JadePalette.celadonMist.opacity(0.65))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .accessibilityValue(active ? (ascending ? ascendingLabel : descendingLabel) : "")
    }
}

public struct JadeResponsiveInspector<Sidebar: View, Content: View, Inspector: View>: View {
    public var compact = false
    public var showsSidebar = true
    public var showsInspector = true
    @ViewBuilder public var sidebar: () -> Sidebar
    @ViewBuilder public var content: () -> Content
    @ViewBuilder public var inspector: () -> Inspector

    public init(
        compact: Bool = false,
        showsSidebar: Bool = true,
        showsInspector: Bool = true,
        @ViewBuilder sidebar: @escaping () -> Sidebar,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder inspector: @escaping () -> Inspector
    ) {
        self.compact = compact
        self.showsSidebar = showsSidebar
        self.showsInspector = showsInspector
        self.sidebar = sidebar
        self.content = content
        self.inspector = inspector
    }

    @State private var availableWidth: CGFloat = 0

    public var body: some View {
        let minimum = 140 + (showsSidebar ? 94 + JadeLayout.columnSpacing : 0)
            + (showsInspector ? 145 + JadeLayout.columnSpacing : 0)
        let inline = !compact && availableWidth >= minimum
        let layout = inline ? AnyLayout(HStackLayout(alignment: .top, spacing: JadeLayout.columnSpacing))
                            : AnyLayout(VStackLayout(alignment: .leading, spacing: JadeLayout.columnSpacing))
        layout {
            if showsSidebar {
                sidebar().frame(minWidth: inline ? 94 : nil, maxWidth: inline ? 122 : .infinity, alignment: .topLeading)
            }
            content().frame(minWidth: inline ? 140 : nil, maxWidth: .infinity, alignment: .topLeading)
            if showsInspector {
                inspector().frame(minWidth: inline ? 145 : nil, maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
    }
}

public struct JadeOutlineItem: Identifiable, Hashable {
    public let id: String
    public let title: String
    public var children: [JadeOutlineItem] = []

    public init(id: String, title: String, children: [JadeOutlineItem] = []) {
        self.id = id
        self.title = title
        self.children = children
    }

    public func path(to target: String) -> [JadeOutlineItem]? {
        if id == target { return [self] }
        for child in children {
            if let path = child.path(to: target) { return [self] + path }
        }
        return nil
    }

    public func visible(expanded: Set<String>) -> [JadeOutlineItem] {
        [self] + (expanded.contains(id) ? children.flatMap { $0.visible(expanded: expanded) } : [])
    }
}

public struct JadeHierarchyBrowser: View {
    public let root: JadeOutlineItem
    public let pathLabel: String
    public let expandedLabel: String
    public let collapsedLabel: String
    @Binding public var selection: String
    @Binding public var expanded: Set<String>

    public init(
        root: JadeOutlineItem,
        pathLabel: String,
        expandedLabel: String,
        collapsedLabel: String,
        selection: Binding<String>,
        expanded: Binding<Set<String>>
    ) {
        self.root = root
        self.pathLabel = pathLabel
        self.expandedLabel = expandedLabel
        self.collapsedLabel = collapsedLabel
        self._selection = selection
        self._expanded = expanded
    }

    @FocusState private var focused: Bool
    @State private var pathPopoverPresented = false

    public var body: some View {
        let path = root.path(to: selection) ?? [root]
        let isTreeFocused = focused
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                if path.count > 2 {
                    pathButton(path[0], isCurrent: false)
                    crumbSeparator
                    Button {
                        pathPopoverPresented.toggle()
                    } label: {
                        Text("…")
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(JadePalette.deep)
                            .padding(.horizontal, 7)
                            .frame(height: 22)
                            .background {
                                JadeStoneSurface(shape: Capsule(), material: .muttonFatWhite, elevation: 0.45)
                            }
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .accessibilityLabel(pathLabel)
                    .jadePopover(isPresented: $pathPopoverPresented, edge: .bottom) {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(path.dropFirst().dropLast()) { item in
                                JadeSelectableRow(item.title, selected: false, height: 32, action: {
                                    select(item)
                                    pathPopoverPresented = false
                                }, leading: {
                                    JadeIcon(name: .folderOpen, size: 16, style: .duoJade)
                                })
                            }
                        }
                        .padding(6)
                        .frame(minWidth: 160)
                        .foregroundStyle(JadePalette.ink)
                    }
                    crumbSeparator
                    pathButton(path[path.count - 1], isCurrent: true)
                } else {
                    ForEach(Array(path.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { crumbSeparator }
                        pathButton(item, isCurrent: index == path.count - 1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .jadeSurface(.inset, radius: 10)

            VStack(alignment: .leading, spacing: 3) {
                ForEach(root.visible(expanded: expanded)) { item in
                    let isFolder = !item.children.isEmpty
                    let isExpanded = expanded.contains(item.id)
                    HStack(spacing: 5) {
                        if isFolder {
                            Button { toggle(item) } label: {
                                JadeIcon(name: .chevronDown, size: 13, style: .engraved, monochromeColor: JadePalette.deep)
                                    .rotationEffect(.degrees(isExpanded ? 0 : -90))
                                    .frame(width: 22, height: 24)
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                            .accessibilityLabel(item.title)
                            .accessibilityValue(isExpanded ? expandedLabel : collapsedLabel)
                        } else { Spacer().frame(width: 22) }
                        Button { select(item) } label: {
                            HStack(spacing: 6) {
                                JadeIcon(
                                    name: isFolder ? (isExpanded ? .folderOpen : .files) : .document,
                                    size: 18,
                                    style: .duoJade
                                )
                                Text(item.title)
                                    .font(JadeTypography.controlCompact)
                                    .foregroundStyle(JadePalette.ink)
                                Spacer(minLength: 0)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).focusEffectDisabled().accessibilityAddTraits(selection == item.id ? .isSelected : [])
                    }
                    .padding(.leading, CGFloat((root.path(to: item.id)?.count ?? 1) - 1) * 14)
                    .padding(.horizontal, 5).frame(minHeight: 29)
                    .background { if item.id == selection { JadeSelectionLozenge(radius: 8) } }
                }
            }
            .focusable().focused($focused)
            .jadeFocusRing(isTreeFocused, in: RoundedRectangle(cornerRadius: 10, style: .continuous), outset: 1)
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { key in
                let visible = root.visible(expanded: expanded)
                guard let index = visible.firstIndex(where: { $0.id == selection }) else { select(root); return .handled }
                let item = visible[index]
                switch key.key {
                case .upArrow: select(visible[max(0, index - 1)])
                case .downArrow: select(visible[min(visible.count - 1, index + 1)])
                case .rightArrow:
                    if item.children.isEmpty { return .ignored }
                    if !expanded.contains(item.id) { expanded.insert(item.id) }
                    else if let child = item.children.first { select(child) }
                default:
                    if !item.children.isEmpty, expanded.contains(item.id) { expanded.remove(item.id) }
                    else if let parent = root.path(to: item.id)?.dropLast().last { select(parent) }
                }
                return .handled
            }
        }
    }

    private var crumbSeparator: some View {
        JadeIcon(name: .chevronRight, size: 11, style: .engraved, monochromeColor: JadePalette.muted)
            .accessibilityHidden(true)
    }

    private func pathButton(_ item: JadeOutlineItem, isCurrent: Bool) -> some View {
        Button(item.title) { select(item) }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .font(JadeTypography.captionMedium)
            .foregroundStyle(isCurrent ? JadePalette.ink : JadePalette.deep)
            .lineLimit(1)
    }
    private func toggle(_ item: JadeOutlineItem) {
        if expanded.contains(item.id) {
            expanded.remove(item.id)
            if item.path(to: selection) != nil { selection = item.id }
        } else { expanded.insert(item.id) }
        focused = true
    }
    private func select(_ item: JadeOutlineItem) {
        selection = item.id
        for ancestor in (root.path(to: item.id) ?? []).dropLast() { expanded.insert(ancestor.id) }
        focused = true
    }
}
