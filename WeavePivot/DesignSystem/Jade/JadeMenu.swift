import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Custom Liquid Celadon Jade Menu Model

public enum JadeMenuRole: Sendable, Equatable {
    case standard
    case destructive
}

public struct JadeMenuEntry: Identifiable {
    public enum Kind {
        case action(
            title: String,
            icon: JadeIconName?,
            shortcut: String?,
            role: JadeMenuRole,
            isSelected: Bool,
            isEnabled: Bool,
            action: @MainActor () -> Void
        )
        case submenu(
            title: String,
            icon: JadeIconName?,
            isEnabled: Bool,
            children: [JadeMenuEntry]
        )
        case divider
        case section(String)
    }

    public let id: String
    public let kind: Kind

    public init(id: String, kind: Kind) {
        self.id = id
        self.kind = kind
    }

    public var isFocusable: Bool {
        switch kind {
        case let .action(_, _, _, _, _, isEnabled, _):
            return isEnabled
        case let .submenu(_, _, isEnabled, children):
            return isEnabled && !children.isEmpty
        case .divider, .section:
            return false
        }
    }

    public var isSelectedAction: Bool {
        if case let .action(_, _, _, _, isSelected, _, _) = kind {
            return isSelected
        }
        return false
    }

    public static func item(
        _ title: String,
        id: String? = nil,
        icon: JadeIconName? = nil,
        shortcut: String? = nil,
        role: JadeMenuRole = .standard,
        selected: Bool = false,
        enabled: Bool = true,
        action: @escaping @MainActor () -> Void
    ) -> JadeMenuEntry {
        JadeMenuEntry(
            id: id ?? "item:\(title):\(icon?.rawValue ?? ""):\(shortcut ?? "")",
            kind: .action(
                title: title,
                icon: icon,
                shortcut: shortcut,
                role: role,
                isSelected: selected,
                isEnabled: enabled,
                action: action
            )
        )
    }

    public static func submenu(
        _ title: String,
        id: String? = nil,
        icon: JadeIconName? = nil,
        enabled: Bool = true,
        items: [JadeMenuEntry]
    ) -> JadeMenuEntry {
        JadeMenuEntry(
            id: id ?? "submenu:\(title)",
            kind: .submenu(title: title, icon: icon, isEnabled: enabled, children: items)
        )
    }

    public static func submenu(
        _ title: String,
        id: String? = nil,
        icon: JadeIconName? = nil,
        enabled: Bool = true,
        @JadeMenuBuilder items: () -> [JadeMenuEntry]
    ) -> JadeMenuEntry {
        .submenu(title, id: id, icon: icon, enabled: enabled, items: items())
    }

    public static func divider(id: String = UUID().uuidString) -> JadeMenuEntry {
        JadeMenuEntry(id: "divider:\(id)", kind: .divider)
    }

    public static func section(_ title: String, id: String? = nil) -> JadeMenuEntry {
        JadeMenuEntry(id: id ?? "section:\(title)", kind: .section(title))
    }
}

@resultBuilder
public enum JadeMenuBuilder {
    public static func buildBlock(_ components: [JadeMenuEntry]...) -> [JadeMenuEntry] {
        components.flatMap { $0 }
    }

    public static func buildExpression(_ expression: JadeMenuEntry) -> [JadeMenuEntry] {
        [expression]
    }

    public static func buildExpression(_ expression: [JadeMenuEntry]) -> [JadeMenuEntry] {
        expression
    }

    public static func buildOptional(_ component: [JadeMenuEntry]?) -> [JadeMenuEntry] {
        component ?? []
    }

    public static func buildEither(first component: [JadeMenuEntry]) -> [JadeMenuEntry] {
        component
    }

    public static func buildEither(second component: [JadeMenuEntry]) -> [JadeMenuEntry] {
        component
    }

    public static func buildArray(_ components: [[JadeMenuEntry]]) -> [JadeMenuEntry] {
        components.flatMap { $0 }
    }
}

// MARK: - Pure Screen-Space Placement Math (AppKit Bottom-Up Coordinates)

struct JadeMenuLayout: Sendable, Equatable {
    /// AppKit screen-space bottom-left origin of the total menu callout frame (body + beak).
    let origin: CGPoint
    /// Total menu callout bounding size including the protruding beak along `arrow.edge`.
    let totalSize: CGSize
    /// Resolved beak edge and local SwiftUI offset pointing at the trigger, cursor, or parent submenu row.
    let arrow: JadeCalloutArrow
}

enum JadeMenuPlacement {
    static let defaultGap: CGFloat = 6
    static let defaultScreenMargin: CGFloat = 8
    static let standardRowHeight: CGFloat = 30

    /// Status items can be mirrored by macOS on a display other than the AppKit button's window.
    static func menuBarAnchor(
        buttonFrame: CGRect?,
        pointer: CGPoint?,
        screenFrame: CGRect,
        thickness: CGFloat
    ) -> CGRect? {
        if let buttonFrame, screenFrame.intersects(buttonFrame),
           pointer.map({ buttonFrame.insetBy(dx: -6, dy: -6).contains($0) }) ?? true {
            return buttonFrame
        }
        guard let pointer, screenFrame.contains(pointer) else { return nil }
        let width = max(16, buttonFrame?.width ?? 20)
        let x = clamp(pointer.x - width / 2, min: screenFrame.minX, max: screenFrame.maxX - width)
        return CGRect(x: x, y: screenFrame.maxY - thickness, width: width, height: thickness)
    }

    /// An unattached hosting view can return a zero fitting size on the first presentation.
    static func bodySize(
        from fittingSize: CGSize,
        padding: JadeCalloutShadowPadding,
        arrowEdge: JadeCalloutArrowEdge,
        entries: [JadeMenuEntry],
        viewportHeight: CGFloat?
    ) -> CGSize {
        let beak = JadeCalloutMetrics.menu.arrowHeight
        let width = fittingSize.width - padding.horizontalTotal - (arrowEdge.isVertical ? 0 : beak)
        let height = fittingSize.height - padding.verticalTotal - (arrowEdge.isVertical ? beak : 0)
        let estimatedHeight = estimateRowOffset(in: entries, at: entries.count) + 5
        return CGSize(
            width: width.isFinite && width >= 168 ? width : 228,
            height: height.isFinite && height > 10 ? height : min(estimatedHeight, viewportHeight ?? estimatedHeight)
        )
    }

    static func resolveDropdown(
        bodySize: CGSize,
        anchorFrame: CGRect,
        visibleScreenFrame: CGRect,
        arrowHeight: CGFloat = JadeCalloutMetrics.menu.arrowHeight,
        tipGap: CGFloat = JadeCalloutMetrics.menu.tipGap,
        margin: CGFloat = defaultScreenMargin
    ) -> JadeMenuLayout {
        let totalSize = CGSize(width: bodySize.width, height: bodySize.height + arrowHeight)
        let minX = visibleScreenFrame.minX + margin
        let maxX = max(minX, visibleScreenFrame.maxX - margin - totalSize.width)
        let minY = visibleScreenFrame.minY + margin
        let maxY = max(minY, visibleScreenFrame.maxY - margin - totalSize.height)

        let belowY = anchorFrame.minY - tipGap - totalSize.height
        let aboveY = anchorFrame.maxY + tipGap
        let spaceBelow = anchorFrame.minY - visibleScreenFrame.minY
        let spaceAbove = visibleScreenFrame.maxY - anchorFrame.maxY

        let placedBelow = belowY >= minY ? true : (aboveY <= maxY ? false : !(spaceAbove > spaceBelow))
        let rawY = placedBelow ? belowY : aboveY
        let rawX = anchorFrame.midX - totalSize.width / 2

        let origin = CGPoint(
            x: round(clamp(rawX, min: minX, max: maxX)),
            y: round(clamp(rawY, min: minY, max: maxY))
        )
        let arrowEdge: JadeCalloutArrowEdge = placedBelow ? .top : .bottom
        let arrowOffset = anchorFrame.midX - origin.x
        return JadeMenuLayout(
            origin: origin,
            totalSize: totalSize,
            arrow: JadeCalloutArrow(edge: arrowEdge, offset: arrowOffset)
        )
    }

    static func resolveContext(
        bodySize: CGSize,
        cursorPoint: CGPoint,
        visibleScreenFrame: CGRect,
        arrowHeight: CGFloat = JadeCalloutMetrics.menu.arrowHeight,
        tipGap: CGFloat = JadeCalloutMetrics.contextMenuTipGap,
        margin: CGFloat = defaultScreenMargin
    ) -> JadeMenuLayout {
        let totalSize = CGSize(width: bodySize.width, height: bodySize.height + arrowHeight)
        let minX = visibleScreenFrame.minX + margin
        let maxX = max(minX, visibleScreenFrame.maxX - margin - totalSize.width)
        let minY = visibleScreenFrame.minY + margin
        let maxY = max(minY, visibleScreenFrame.maxY - margin - totalSize.height)

        let belowY = cursorPoint.y - tipGap - totalSize.height
        let aboveY = cursorPoint.y + tipGap
        let spaceBelow = cursorPoint.y - visibleScreenFrame.minY
        let spaceAbove = visibleScreenFrame.maxY - cursorPoint.y

        let placedBelow = belowY >= minY ? true : (aboveY <= maxY ? false : !(spaceAbove > spaceBelow))
        let rawY = placedBelow ? belowY : aboveY
        let rawX = cursorPoint.x - totalSize.width / 2

        let origin = CGPoint(
            x: round(clamp(rawX, min: minX, max: maxX)),
            y: round(clamp(rawY, min: minY, max: maxY))
        )
        let arrowEdge: JadeCalloutArrowEdge = placedBelow ? .top : .bottom
        let arrowOffset = cursorPoint.x - origin.x
        return JadeMenuLayout(
            origin: origin,
            totalSize: totalSize,
            arrow: JadeCalloutArrow(edge: arrowEdge, offset: arrowOffset)
        )
    }

    static func resolveSubmenu(
        bodySize: CGSize,
        parentBodyFrame: CGRect,
        rowTopOffsetFromBodyTop: CGFloat,
        rowHeight: CGFloat = standardRowHeight,
        visibleScreenFrame: CGRect,
        arrowHeight: CGFloat = JadeCalloutMetrics.menu.arrowHeight,
        tipGap: CGFloat = JadeCalloutMetrics.submenuTipGap,
        margin: CGFloat = defaultScreenMargin
    ) -> JadeMenuLayout {
        let totalSize = CGSize(width: bodySize.width + arrowHeight, height: bodySize.height)
        let minX = visibleScreenFrame.minX + margin
        let maxX = max(minX, visibleScreenFrame.maxX - margin - totalSize.width)
        let minY = visibleScreenFrame.minY + margin
        let maxY = max(minY, visibleScreenFrame.maxY - margin - totalSize.height)

        let rightX = parentBodyFrame.maxX + tipGap
        let leftX = parentBodyFrame.minX - tipGap - totalSize.width
        let spaceRight = visibleScreenFrame.maxX - parentBodyFrame.maxX
        let spaceLeft = parentBodyFrame.minX - visibleScreenFrame.minX

        let placedRight = rightX <= maxX ? true : (leftX >= minX ? false : (spaceRight >= spaceLeft))
        let rawX = placedRight ? rightX : leftX

        let rowTopY = parentBodyFrame.maxY - rowTopOffsetFromBodyTop + 5
        let rawY = rowTopY - totalSize.height

        let origin = CGPoint(
            x: round(clamp(rawX, min: minX, max: maxX)),
            y: round(clamp(rawY, min: minY, max: maxY))
        )
        let arrowEdge: JadeCalloutArrowEdge = placedRight ? .leading : .trailing
        let rowCenterY = parentBodyFrame.maxY - (rowTopOffsetFromBodyTop + rowHeight / 2)
        // Convert AppKit bottom-up `rowCenterY` into SwiftUI top-down Y offset from submenu top.
        let arrowOffset = (origin.y + totalSize.height) - rowCenterY
        return JadeMenuLayout(
            origin: origin,
            totalSize: totalSize,
            arrow: JadeCalloutArrow(edge: arrowEdge, offset: arrowOffset)
        )
    }

    /// Computes the AppKit screen-space body rectangle of a menu callout by stripping its protruding beak.
    static func bodyFrame(
        fromCalloutFrame frame: CGRect,
        arrow: JadeCalloutArrow?,
        arrowHeight: CGFloat = JadeCalloutMetrics.menu.arrowHeight
    ) -> CGRect {
        guard let arrow else { return frame }
        switch arrow.edge {
        case .top:
            return CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: max(1, frame.height - arrowHeight))
        case .bottom:
            return CGRect(x: frame.minX, y: frame.minY + arrowHeight, width: frame.width, height: max(1, frame.height - arrowHeight))
        case .leading:
            return CGRect(x: frame.minX + arrowHeight, y: frame.minY, width: max(1, frame.width - arrowHeight), height: frame.height)
        case .trailing:
            return CGRect(x: frame.minX, y: frame.minY, width: max(1, frame.width - arrowHeight), height: frame.height)
        }
    }

    static func estimateRowOffset(in entries: [JadeMenuEntry], at targetIndex: Int) -> CGFloat {
        var y: CGFloat = 5
        let upper = min(targetIndex, entries.count)
        for idx in 0..<upper {
            switch entries[idx].kind {
            case .divider: y += 10
            case .section: y += 22
            case .action, .submenu: y += 32
            }
        }
        return y
    }

    static func computeDropdownOrigin(
        menuSize: CGSize,
        anchorFrame: CGRect,
        visibleScreenFrame: CGRect,
        gap: CGFloat = defaultGap,
        margin: CGFloat = defaultScreenMargin
    ) -> CGPoint {
        let minY = visibleScreenFrame.minY + margin
        let maxY = visibleScreenFrame.maxY - margin - menuSize.height
        let belowY = anchorFrame.minY - gap - menuSize.height
        let aboveY = anchorFrame.maxY + gap

        let resolvedY: CGFloat
        if belowY >= minY {
            resolvedY = belowY
        } else if aboveY <= maxY {
            resolvedY = aboveY
        } else {
            let spaceBelow = anchorFrame.minY - visibleScreenFrame.minY
            let spaceAbove = visibleScreenFrame.maxY - anchorFrame.maxY
            resolvedY = spaceAbove > spaceBelow ? aboveY : belowY
        }

        let clampedX = clamp(
            anchorFrame.minX,
            min: visibleScreenFrame.minX + margin,
            max: max(visibleScreenFrame.minX + margin, visibleScreenFrame.maxX - margin - menuSize.width)
        )
        let clampedY = clamp(resolvedY, min: minY, max: max(minY, maxY))
        return CGPoint(x: round(clampedX), y: round(clampedY))
    }

    static func computeContextOrigin(
        menuSize: CGSize,
        cursorPoint: CGPoint,
        visibleScreenFrame: CGRect,
        margin: CGFloat = defaultScreenMargin
    ) -> CGPoint {
        let minX = visibleScreenFrame.minX + margin
        let maxX = max(minX, visibleScreenFrame.maxX - margin - menuSize.width)
        let minY = visibleScreenFrame.minY + margin
        let maxY = max(minY, visibleScreenFrame.maxY - margin - menuSize.height)

        let preferredRightX = cursorPoint.x + 2
        let resolvedX = (preferredRightX + menuSize.width <= visibleScreenFrame.maxX - margin)
            ? preferredRightX
            : (cursorPoint.x - menuSize.width - 2)

        let preferredBelowY = cursorPoint.y - menuSize.height - 2
        let resolvedY = (preferredBelowY >= minY)
            ? preferredBelowY
            : (cursorPoint.y + 2)

        return CGPoint(
            x: round(clamp(resolvedX, min: minX, max: maxX)),
            y: round(clamp(resolvedY, min: minY, max: maxY))
        )
    }

    static func computeSubmenuOrigin(
        submenuSize: CGSize,
        parentMenuFrame: CGRect,
        rowTopOffsetFromMenuTop: CGFloat,
        visibleScreenFrame: CGRect,
        margin: CGFloat = defaultScreenMargin
    ) -> CGPoint {
        let minX = visibleScreenFrame.minX + margin
        let maxX = max(minX, visibleScreenFrame.maxX - margin - submenuSize.width)
        let minY = visibleScreenFrame.minY + margin
        let maxY = max(minY, visibleScreenFrame.maxY - margin - submenuSize.height)

        let rightX = parentMenuFrame.maxX - 4
        let leftX = parentMenuFrame.minX - submenuSize.width + 4
        let resolvedX = (rightX + submenuSize.width <= visibleScreenFrame.maxX - margin) ? rightX : leftX

        let rowTopY = parentMenuFrame.maxY - rowTopOffsetFromMenuTop + 5
        let resolvedY = rowTopY - submenuSize.height

        return CGPoint(
            x: round(clamp(resolvedX, min: minX, max: maxX)),
            y: round(clamp(resolvedY, min: minY, max: maxY))
        )
    }

    static func nextFocusableID(
        in entries: [JadeMenuEntry],
        current: String?,
        step: Int
    ) -> String? {
        let focusable = entries.filter(\.isFocusable)
        guard !focusable.isEmpty else { return nil }
        guard let current, let idx = focusable.firstIndex(where: { $0.id == current }) else {
            return step >= 0 ? focusable.first?.id : focusable.last?.id
        }
        let next = (idx + step + focusable.count) % focusable.count
        return focusable[next].id
    }

    private static func clamp(_ value: CGFloat, min lower: CGFloat, max upper: CGFloat) -> CGFloat {
        Swift.min(Swift.max(value, lower), upper)
    }
}

// MARK: - Menu Highlight Session State

@Observable
@MainActor
final class JadeMenuHighlightModel {
    var viewportOffset: CGFloat = 0
    var highlightedID: String?
    var activeSubmenuID: String?
}

// MARK: - Sculpted Liquid Celadon Jade Menu Surface

/// Sculpted floating menu callout surface used by dropdowns, split buttons, submenus, and right-click context menus.
struct JadeMenuSurface: View {
    let entries: [JadeMenuEntry]
    @Bindable var highlight: JadeMenuHighlightModel
    var arrow: JadeCalloutArrow? = JadeCalloutArrow(edge: .top)
    var onExecute: (@MainActor () -> Void) -> Void
    var onHoverSubmenu: ((String, CGFloat, [JadeMenuEntry]) -> Void)?
    var onLeaveSubmenu: (() -> Void)?
    var viewportHeight: CGFloat?

    @Namespace private var scrollSpace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    private var showsSelectionGutter: Bool {
        entries.contains(where: \.isSelectedAction)
    }

    private var isObsidianGold: Bool { surfacePalette == .obsidianGold }

    private var mutedForeground: Color {
        isObsidianGold ? Color(red: 0.77, green: 0.69, blue: 0.56) : JadePalette.muted
    }

    private var primaryForeground: Color {
        isObsidianGold ? Color(red: 0.98, green: 0.95, blue: 0.89) : JadePalette.ink
    }

    var body: some View {
        entryList
            .padding(5)
            .frame(minWidth: 168, maxWidth: 288, alignment: .leading)
            .foregroundStyle(primaryForeground)
            .jadeCalloutChrome(metrics: .menu, arrow: arrow, elevation: .menu)
    }

    @ViewBuilder private var entryList: some View {
        if let viewportHeight, JadeMenuPlacement.estimateRowOffset(in: entries, at: entries.count) > viewportHeight {
            let coordinateSpace = scrollSpace
            ScrollViewReader { proxy in
                JadeScrollViewport {
                    entryRows
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(coordinateSpace)).minY } action: { minY in
                            highlight.viewportOffset = minY
                            if highlight.activeSubmenuID != nil { onLeaveSubmenu?() }
                        }
                }
                .coordinateSpace(name: coordinateSpace)
                .frame(height: viewportHeight)
                .onChange(of: highlight.highlightedID) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
        } else {
            entryRows
        }
    }

    private var entryRows: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                entryRow(entry, index: index)
            }
        }
    }

    @ViewBuilder
    private func entryRow(_ entry: JadeMenuEntry, index: Int) -> some View {
        switch entry.kind {
        case .divider:
            JadeDivider(opacity: 0.22)
                .padding(.horizontal, 8)
                .padding(.vertical, 1)

        case let .section(heading):
            Text(heading)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(mutedForeground)
                .lineLimit(1)
                .padding(.horizontal, 9)
                .padding(.top, index == 0 ? 3 : 6)
                .padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)

        case let .action(title, icon, shortcut, role, isSelected, isEnabled, action):
            let isHighlighted = highlight.highlightedID == entry.id && isEnabled
            let isDestructive = role == .destructive
            Button {
                guard isEnabled else { return }
                onExecute(action)
            } label: {
                HStack(spacing: 7.5) {
                    if showsSelectionGutter {
                        JadeIcon(
                            name: .check,
                            size: 12.5,
                            style: .engraved,
                            monochromeColor: isDestructive
                                ? JadeMaterial.destructiveForeground(for: colorScheme)
                                : accentMaterial.resolvedSoftSelectionSpec(for: colorScheme).foreground
                        )
                        .opacity(isSelected ? 1 : 0)
                        .frame(width: 13)
                    }

                    if let icon {
                        menuRowIcon(icon, isDestructive: isDestructive, isHighlighted: isHighlighted, isEnabled: isEnabled)
                            .frame(width: 16, height: 16)
                    }

                    Text(title)
                        .font(JadeTypography.controlCompact)
                        .foregroundStyle(rowForeground(isDestructive: isDestructive, isEnabled: isEnabled, isHighlighted: isHighlighted))
                        .lineLimit(1)

                    Spacer(minLength: 10)

                    if let shortcut, !shortcut.isEmpty {
                        JadeKeycapBadge(shortcut, tone: isObsidianGold ? .onDark : .standard)
                            .fixedSize()
                    }
                }
                .padding(.horizontal, 9)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .background {
                    rowHighlightBackground(isHighlighted: isHighlighted, isDestructive: isDestructive)
                }
                .contentShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            }
            .buttonStyle(.plain)
            .jadeCursor(.pointer)
            .focusEffectDisabled()
            .disabled(!isEnabled)
            .onHover { hovering in
                guard isEnabled else { return }
                if hovering {
                    highlight.highlightedID = entry.id
                    if highlight.activeSubmenuID != nil {
                        highlight.activeSubmenuID = nil
                        onLeaveSubmenu?()
                    }
                } else if highlight.highlightedID == entry.id {
                    highlight.highlightedID = nil
                }
            }
            .accessibilityLabel(title)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

        case let .submenu(title, icon, isEnabled, children):
            let isOpen = highlight.activeSubmenuID == entry.id
            let isHighlighted = (highlight.highlightedID == entry.id || isOpen) && isEnabled
            let estimatedRowOffset = estimateRowOffset(at: index)
            Button {
                guard isEnabled, !children.isEmpty else { return }
                highlight.highlightedID = entry.id
                highlight.activeSubmenuID = entry.id
                onHoverSubmenu?(entry.id, estimatedRowOffset, children)
            } label: {
                HStack(spacing: 7.5) {
                    if showsSelectionGutter {
                        Color.clear.frame(width: 13, height: 1)
                    }

                    if let icon {
                        menuRowIcon(icon, isDestructive: false, isHighlighted: isHighlighted, isEnabled: isEnabled)
                            .frame(width: 16, height: 16)
                    }

                    Text(title)
                        .font(JadeTypography.controlCompact)
                        .foregroundStyle(rowForeground(isDestructive: false, isEnabled: isEnabled, isHighlighted: isHighlighted))
                        .lineLimit(1)

                    Spacer(minLength: 12)

                    JadeIcon(
                        name: .chevronRight,
                        size: 11,
                        style: .engraved,
                        monochromeColor: isEnabled ? rowForeground(
                            isDestructive: false, isEnabled: true, isHighlighted: isHighlighted
                        ).opacity(0.8) : mutedForeground
                    )
                }
                .padding(.horizontal, 9)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .background {
                    rowHighlightBackground(isHighlighted: isHighlighted, isDestructive: false)
                }
                .contentShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            }
            .buttonStyle(.plain)
            .jadeCursor(.pointer)
            .focusEffectDisabled()
            .disabled(!isEnabled || children.isEmpty)
            .onHover { hovering in
                guard isEnabled, !children.isEmpty else { return }
                if hovering {
                    highlight.highlightedID = entry.id
                    highlight.activeSubmenuID = entry.id
                    onHoverSubmenu?(entry.id, estimatedRowOffset, children)
                } else if highlight.highlightedID == entry.id && !isOpen {
                    highlight.highlightedID = nil
                }
            }
            .accessibilityLabel(title)
        }
    }

    @ViewBuilder
    private func menuRowIcon(
        _ icon: JadeIconName,
        isDestructive: Bool,
        isHighlighted: Bool,
        isEnabled: Bool
    ) -> some View {
        if isDestructive {
            JadeIcon(
                name: icon,
                size: 15,
                style: .relief,
                material: .cinnabarRed,
                active: isHighlighted
            )
            .opacity(isEnabled ? 1 : 0.45)
        } else {
            JadeIcon(
                name: icon,
                size: 15.5,
                style: .duoJade,
                active: isHighlighted
            )
            .opacity(isEnabled ? 1 : 0.45)
        }
    }

    private func rowForeground(isDestructive: Bool, isEnabled: Bool, isHighlighted: Bool) -> Color {
        if !isEnabled { return mutedForeground }
        if isDestructive { return JadeMaterial.destructiveForeground(for: colorScheme) }
        if isObsidianGold { return primaryForeground }
        return isHighlighted ? accentMaterial.resolvedSoftSelectionSpec(for: colorScheme).foreground : primaryForeground
    }

    @ViewBuilder
    private func rowHighlightBackground(isHighlighted: Bool, isDestructive: Bool) -> some View {
        if isHighlighted {
            let shape = RoundedRectangle(cornerRadius: 8.5, style: .continuous)
            let spec = isDestructive
                ? JadeMaterial.cinnabarRed.resolvedSoftSelectionSpec(for: colorScheme)
                : accentMaterial.resolvedSoftSelectionSpec(for: colorScheme)
            if isObsidianGold && !isDestructive {
                let gold = JadeMaterial.obsidianGold.resolvedIconBackSpec(for: .dark).crown
                shape.fill(gold.opacity(flat ? 0.20 : 0.15))
                    .overlay(shape.strokeBorder(gold.opacity(0.45), lineWidth: 0.9))
            } else if flat {
                shape.fill(spec.body.opacity(0.24))
                    .overlay(shape.strokeBorder(spec.deepEdge.opacity(0.35), lineWidth: 0.9))
            } else {
                shape.fill(
                    LinearGradient(
                        colors: [
                            spec.crown.opacity(isDestructive ? 0.34 : 0.56),
                            spec.body.opacity(isDestructive ? 0.24 : 0.42)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.75), spec.deepEdge.opacity(0.18)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                }
            }
        }
    }

    private func estimateRowOffset(at targetIndex: Int) -> CGFloat {
        JadeMenuPlacement.estimateRowOffset(in: entries, at: targetIndex) + highlight.viewportOffset
    }
}

// MARK: - Single Floating Jade Menu Presenter (Dropdown + Split + Submenu + Context Menu)

@MainActor
private final class JadeMenuPanel: NSPanel {
    var acceptsMenuBarKeyboard = false

    override var canBecomeKey: Bool {
        acceptsMenuBarKeyboard || super.canBecomeKey
    }
}

@MainActor
public final class JadeMenuPresenter {
    public static let shared = JadeMenuPresenter()

    private var panel: JadeMenuPanel?
    private var submenuPanel: JadeMenuPanel?
    private var rootStageView: JadeFloatingStageView?
    private var submenuStageView: JadeFloatingStageView?
    private var rootHostingView: JadeCalloutHostingView<AnyView>?
    private var submenuHostingView: JadeCalloutHostingView<AnyView>?
    private let rootMotion = JadeFloatingSurfaceMotion()
    private let submenuMotion = JadeFloatingSurfaceMotion()
    private var activeToken: UUID?
    private weak var activeTriggerView: NSView?
    private weak var hostWindow: NSWindow?
    private var currentEntries: [JadeMenuEntry] = []
    private var currentSubmenuEntries: [JadeMenuEntry] = []
    private var currentAccent: JadeMaterial = .celadonJade
    private var currentPalette: JadeSurfacePalette = .celadon
    private var currentRootArrow: JadeCalloutArrow? = JadeCalloutArrow(edge: .top)
    private var currentRootPadding: JadeCalloutShadowPadding = .forElevation(.menu, arrowEdge: .top)
    private var activeRootCalloutLocalRect: CGRect = .zero
    private var activeSubmenuCalloutLocalRect: CGRect = .zero
    private var rootHighlight = JadeMenuHighlightModel()
    private var submenuHighlight = JadeMenuHighlightModel()
    private var onDismiss: (@MainActor () -> Void)?
    private var presentationGeneration: UInt64 = 0

    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?
    private var localKeyMonitor: Any?
    private var localScrollMonitor: Any?
    private var resignWindowObserver: NSObjectProtocol?
    private var resignAppObserver: NSObjectProtocol?

    public private(set) var isVisible = false
    /// Optional host hook invoked synchronously right before any Jade menu presents (e.g. to cancel
    /// pending notch hover-wake timers or dismiss unrelated top-edge overlays).
    public var onWillPresent: (@MainActor (_ hostWindow: NSWindow?) -> Void)?

    private init() {}

    isolated deinit {
        removeMonitors()
    }

    public func isShowing(token: UUID) -> Bool {
        isVisible && activeToken == token
    }

    /// Returns whether the currently visible menu is anchored to `window`.
    public func isAnchored(to window: NSWindow?) -> Bool {
        guard isVisible, let window else { return false }
        return hostWindow === window
    }

    public func presentDropdown(
        token: UUID,
        from anchorView: NSView,
        entries: [JadeMenuEntry],
        accentMaterial: JadeMaterial,
        surfacePalette: JadeSurfacePalette = .celadon,
        fromMenuBar: Bool = false,
        onDismiss: (@MainActor () -> Void)? = nil
    ) {
        guard !entries.isEmpty else {
            onDismiss?()
            return
        }
        let window = anchorView.window
        let buttonFrame: CGRect? = window.flatMap { window in
            guard window.isVisible else { return nil }
            let frame = window.convertToScreen(anchorView.convert(anchorView.bounds, to: nil))
            return frame.isEmpty ? nil : frame
        }
        let screen: NSScreen?
        let anchorInScreen: CGRect
        if fromMenuBar {
            let eventType = NSApp?.currentEvent?.type
            let pointer = eventType == .leftMouseUp || eventType == .rightMouseUp
                ? NSEvent.mouseLocation
                : nil
            screen = pointer.flatMap { point in NSScreen.screens.first { $0.frame.contains(point) } }
                ?? window?.screen ?? NSScreen.main
            guard let screen,
                  let bounds = JadeMenuPlacement.menuBarAnchor(
                      buttonFrame: buttonFrame, pointer: pointer, screenFrame: screen.frame,
                      thickness: NSStatusBar.system.thickness
                  ) else {
                onDismiss?()
                return
            }
            anchorInScreen = bounds
        } else if let buttonFrame {
            screen = window?.screen ?? NSScreen.main
            anchorInScreen = buttonFrame
        } else {
            onDismiss?()
            return
        }

        let boundingFrame = JadeCalloutScreenBounds.boundingFrame(
            for: window,
            anchorRect: anchorInScreen,
            on: screen
        )

        present(
            token: token,
            hostWindow: window,
            triggerView: anchorView,
            entries: entries,
            accentMaterial: accentMaterial,
            surfacePalette: surfacePalette,
            fromMenuBar: fromMenuBar,
            viewportHeight: fromMenuBar || surfacePalette == .obsidianGold ? max(100, boundingFrame.height - 48) : nil,
            layoutResolver: { bodySize in
                JadeMenuPlacement.resolveDropdown(
                    bodySize: bodySize,
                    anchorFrame: anchorInScreen,
                    visibleScreenFrame: boundingFrame
                )
            },
            onDismiss: onDismiss
        )
    }

    public func presentContextMenu(
        at cursorPoint: CGPoint,
        in hostWindow: NSWindow?,
        token: UUID = UUID(),
        entries: [JadeMenuEntry],
        accentMaterial: JadeMaterial,
        surfacePalette: JadeSurfacePalette = .celadon,
        onDismiss: (@MainActor () -> Void)? = nil
    ) {
        guard !entries.isEmpty else {
            onDismiss?()
            return
        }
        let screen = NSScreen.screens.first(where: { $0.frame.contains(cursorPoint) })
            ?? hostWindow?.screen
            ?? NSScreen.main
        let cursorRect = CGRect(origin: cursorPoint, size: .zero)
        let boundingFrame = JadeCalloutScreenBounds.boundingFrame(
            for: hostWindow,
            anchorRect: cursorRect,
            on: screen
        )

        present(
            token: token,
            hostWindow: hostWindow,
            triggerView: nil,
            entries: entries,
            accentMaterial: accentMaterial,
            surfacePalette: surfacePalette,
            animatedEntry: false,
            viewportHeight: surfacePalette == .obsidianGold ? max(100, boundingFrame.height - 48) : nil,
            layoutResolver: { bodySize in
                JadeMenuPlacement.resolveContext(
                    bodySize: bodySize,
                    cursorPoint: cursorPoint,
                    visibleScreenFrame: boundingFrame
                )
            },
            onDismiss: onDismiss
        )
    }

    public func dismiss() {
        dismiss(animated: true)
    }

    public func dismiss(token: UUID, immediately: Bool = false) {
        guard isShowing(token: token) else { return }
        dismiss(animated: !immediately)
    }

    private func dismiss(animated: Bool) {
        presentationGeneration &+= 1
        let callback = onDismiss
        onDismiss = nil
        activeToken = nil
        activeTriggerView = nil
        hostWindow = nil
        currentEntries = []
        currentSubmenuEntries = []
        currentRootArrow = JadeCalloutArrow(edge: .top)
        rootHighlight.highlightedID = nil
        rootHighlight.activeSubmenuID = nil
        submenuHighlight.highlightedID = nil
        submenuHighlight.activeSubmenuID = nil
        isVisible = false
        removeMonitors()
        if animated {
            submenuPanel?.ignoresMouseEvents = true
            panel?.ignoresMouseEvents = true
            submenuMotion.dismiss(panel: submenuPanel, exitAnimation: JadeMotion.exit)
            rootMotion.dismiss(panel: panel, exitAnimation: JadeMotion.exit)
        } else {
            submenuMotion.snapHidden(panel: submenuPanel)
            rootMotion.snapHidden(panel: panel)
        }
        JadeActiveCursorCoordinator.shared.refreshForCurrentPointer()
        callback?()
    }

    private func present(
        token: UUID,
        hostWindow: NSWindow?,
        triggerView: NSView?,
        entries: [JadeMenuEntry],
        accentMaterial: JadeMaterial,
        surfacePalette: JadeSurfacePalette,
        fromMenuBar: Bool = false,
        animatedEntry: Bool = true,
        viewportHeight: CGFloat? = nil,
        layoutResolver: (CGSize) -> JadeMenuLayout,
        onDismiss: (@MainActor () -> Void)?
    ) {
        presentationGeneration &+= 1
        let wasPanelVisible = self.panel?.isVisible ?? false
        if isVisible {
            let previousDismiss = self.onDismiss
            self.onDismiss = nil
            self.activeToken = nil
            self.isVisible = false
            dismissSubmenu()
            removeMonitors()
            previousDismiss?()
        }
        JadeTooltipPresenter.shared.hideImmediate()
        onWillPresent?(hostWindow)

        self.activeToken = token
        self.activeTriggerView = triggerView
        self.hostWindow = hostWindow
        self.currentEntries = entries
        let paletteAccent: JadeMaterial = surfacePalette == .obsidianGold ? .obsidianGold : accentMaterial
        let scheme: ColorScheme = surfacePalette == .obsidianGold ? .dark : JadeAppearanceRuntime.shared.resolvedColorScheme
        self.currentAccent = paletteAccent
        self.currentPalette = surfacePalette
        self.rootHighlight = JadeMenuHighlightModel()
        self.submenuHighlight = JadeMenuHighlightModel()
        self.onDismiss = onDismiss

        let seedArrow = JadeCalloutArrow(edge: .top)
        let seedPadding = JadeCalloutShadowPadding.forElevation(.menu, arrowEdge: seedArrow.edge)
        let rootMotion = self.rootMotion
        let makeRootView: @MainActor (JadeCalloutArrow, JadeCalloutShadowPadding) -> AnyView = { [weak self] arrow, padding in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(
                JadeFloatingSurfaceContainer(motion: rootMotion) {
                    JadeMenuSurface(
                        entries: self.currentEntries,
                        highlight: self.rootHighlight,
                        arrow: arrow,
                        onExecute: { [weak self] action in
                            self?.dismiss()
                            action()
                        },
                        onHoverSubmenu: { [weak self] id, rowOffset, children in
                            self?.presentSubmenu(id: id, rowOffset: rowOffset, children: children)
                        },
                        onLeaveSubmenu: { [weak self] in
                            self?.dismissSubmenu()
                        },
                        viewportHeight: viewportHeight
                    )
                }
                .padding(padding.edgeInsets)
                .environment(\.jadeAccentMaterial, paletteAccent)
                .environment(\.jadeAppearance, JadeAppearanceRuntime.shared.preferences)
                .environment(\.jadeSurfacePalette, surfacePalette)
                .environment(\.colorScheme, scheme)
                .environment(\.jadeCursorActiveAlways, true)
                .fontDesign(JadeAppearanceRuntime.shared.preferences.fontStyle.swiftUIDesign)
            )
        }

        let panel = ensurePanel(&self.panel)
        panel.acceptsMenuBarKeyboard = fromMenuBar
        panel.becomesKeyOnlyIfNeeded = !fromMenuBar
        let stage = ensureStageView(&self.rootStageView, on: panel)
        let hosting = ensureHostingView(&self.rootHostingView, rootView: makeRootView(seedArrow, seedPadding))
        let bodySize = JadeMenuPlacement.bodySize(
            from: hosting.fittingSize, padding: seedPadding, arrowEdge: seedArrow.edge,
            entries: entries, viewportHeight: viewportHeight
        )
        let layout = layoutResolver(bodySize)
        let resolvedPadding = JadeCalloutShadowPadding.forElevation(.menu, arrowEdge: layout.arrow.edge)
        let arrowSpan = layout.arrow.edge.isVertical ? layout.totalSize.width : layout.totalSize.height
        self.currentRootArrow = layout.arrow
        self.currentRootPadding = resolvedPadding
        if resolvedPadding != seedPadding || !layout.arrow.isVisuallyEquivalent(to: seedArrow, alongSpan: arrowSpan) {
            hosting.rootView = makeRootView(layout.arrow, resolvedPadding)
        }

        let panelFrame = resolvedPadding.panelFrame(forCalloutOrigin: layout.origin, totalSize: layout.totalSize)
        let calloutLocal = resolvedPadding.calloutLocalRect(forPanelSize: panelFrame.size)
        self.activeRootCalloutLocalRect = calloutLocal
        stage.interactiveRect = calloutLocal
        hosting.interactiveRect = calloutLocal

        panel.ignoresMouseEvents = false
        let requiredLevel = max(
            NSWindow.Level.popUpMenu.rawValue,
            (hostWindow?.level.rawValue ?? NSWindow.Level.statusBar.rawValue) + 2
        )
        panel.level = NSWindow.Level(rawValue: requiredLevel)
        panel.minSize = .zero
        stage.mountHostedView(hosting, size: panelFrame.size)
        panel.setFrame(panelFrame, display: false)
        let directional = JadeFloatingSurfaceMotion.directionalParams(for: layout.arrow.edge, travel: 6, scale: 0.94)
        rootMotion.present(
            on: panel,
            anchor: directional.anchor,
            hiddenOffset: directional.offset,
            hiddenScale: directional.scale,
            enterAnimation: JadeMotion.sheet,
            enterSpring: JadeMotion.Preset.sheet.springSpec,
            isRetargetingVisiblePanel: wasPanelVisible,
            animatedEntry: animatedEntry
        )

        isVisible = true
        if fromMenuBar { panel.makeKey() }
        installMonitors(for: hostWindow, fromMenuBar: fromMenuBar)
    }

    private func presentSubmenu(id: String, rowOffset: CGFloat, children: [JadeMenuEntry]) {
        guard isVisible, let parentPanel = panel, !children.isEmpty else { return }
        currentSubmenuEntries = children
        submenuHighlight = JadeMenuHighlightModel()

        let seedArrow = JadeCalloutArrow(edge: .leading)
        let seedPadding = JadeCalloutShadowPadding.forElevation(.menu, arrowEdge: seedArrow.edge)
        let submenuMotion = self.submenuMotion
        let makeSubView: @MainActor (JadeCalloutArrow, JadeCalloutShadowPadding) -> AnyView = { [weak self] arrow, padding in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(
                JadeFloatingSurfaceContainer(motion: submenuMotion) {
                    JadeMenuSurface(
                        entries: self.currentSubmenuEntries,
                        highlight: self.submenuHighlight,
                        arrow: arrow,
                        onExecute: { [weak self] action in
                            self?.dismiss()
                            action()
                        }
                    )
                }
                .padding(padding.edgeInsets)
                .environment(\.jadeAccentMaterial, self.currentAccent)
                .environment(\.jadeAppearance, JadeAppearanceRuntime.shared.preferences)
                .environment(\.jadeSurfacePalette, self.currentPalette)
                .environment(\.colorScheme, self.currentPalette == .obsidianGold ? .dark : JadeAppearanceRuntime.shared.resolvedColorScheme)
                .environment(\.jadeCursorActiveAlways, true)
                .fontDesign(JadeAppearanceRuntime.shared.preferences.fontStyle.swiftUIDesign)
            )
        }

        let subPanel = ensurePanel(&self.submenuPanel)
        let subStage = ensureStageView(&self.submenuStageView, on: subPanel)
        let wasSubVisible = subPanel.isVisible
        let hosting = ensureHostingView(&self.submenuHostingView, rootView: makeSubView(seedArrow, seedPadding))
        let bodySize = JadeMenuPlacement.bodySize(
            from: hosting.fittingSize, padding: seedPadding, arrowEdge: seedArrow.edge,
            entries: children, viewportHeight: nil
        )
        let parentCalloutFrame = currentRootPadding.calloutScreenRect(fromPanelFrame: parentPanel.frame)
        let parentBodyFrame = JadeMenuPlacement.bodyFrame(
            fromCalloutFrame: parentCalloutFrame,
            arrow: currentRootArrow
        )
        let boundingFrame = JadeCalloutScreenBounds.boundingFrame(
            for: hostWindow,
            anchorRect: parentBodyFrame,
            on: parentPanel.screen ?? NSScreen.main
        )

        let layout = JadeMenuPlacement.resolveSubmenu(
            bodySize: bodySize,
            parentBodyFrame: parentBodyFrame,
            rowTopOffsetFromBodyTop: rowOffset,
            visibleScreenFrame: boundingFrame
        )
        let resolvedPadding = JadeCalloutShadowPadding.forElevation(.menu, arrowEdge: layout.arrow.edge)
        let arrowSpan = layout.arrow.edge.isVertical ? layout.totalSize.width : layout.totalSize.height
        if resolvedPadding != seedPadding || !layout.arrow.isVisuallyEquivalent(to: seedArrow, alongSpan: arrowSpan) {
            hosting.rootView = makeSubView(layout.arrow, resolvedPadding)
        }
        let subFrame = resolvedPadding.panelFrame(forCalloutOrigin: layout.origin, totalSize: layout.totalSize)
        let subLocal = resolvedPadding.calloutLocalRect(forPanelSize: subFrame.size)
        self.activeSubmenuCalloutLocalRect = subLocal
        subStage.interactiveRect = subLocal
        hosting.interactiveRect = subLocal

        subPanel.ignoresMouseEvents = false
        subPanel.level = NSWindow.Level(rawValue: parentPanel.level.rawValue + 1)
        subPanel.minSize = .zero
        subStage.mountHostedView(hosting, size: subFrame.size)
        subPanel.setFrame(subFrame, display: false)
        let directional = JadeFloatingSurfaceMotion.directionalParams(for: layout.arrow.edge, travel: 5, scale: 0.95)
        submenuMotion.present(
            on: subPanel,
            anchor: directional.anchor,
            hiddenOffset: directional.offset,
            hiddenScale: directional.scale,
            enterAnimation: JadeMotion.sheet,
            enterSpring: JadeMotion.Preset.sheet.springSpec,
            isRetargetingVisiblePanel: wasSubVisible
        )
    }

    private func ensureStageView(
        _ slot: inout JadeFloatingStageView?,
        on panel: NSPanel
    ) -> JadeFloatingStageView {
        if let existing = slot {
            if panel.contentView !== existing {
                panel.contentView = existing
            }
            return existing
        }
        let created = JadeFloatingStageView(frame: .zero)
        panel.contentView = created
        slot = created
        return created
    }

    private func ensureHostingView(
        _ slot: inout JadeCalloutHostingView<AnyView>?,
        rootView: AnyView
    ) -> JadeCalloutHostingView<AnyView> {
        if let existing = slot {
            existing.rootView = rootView
            return existing
        }
        let created = JadeCalloutHostingView(rootView: rootView)
        created.sizingOptions = [.intrinsicContentSize]
        created.wantsLayer = true
        slot = created
        return created
    }

    private func dismissSubmenu() {
        currentSubmenuEntries = []
        activeSubmenuCalloutLocalRect = .zero
        submenuHighlight.highlightedID = nil
        rootHighlight.activeSubmenuID = nil
        submenuPanel?.ignoresMouseEvents = true
        submenuMotion.dismiss(panel: submenuPanel, exitAnimation: JadeMotion.exit, exitSpring: JadeMotion.Preset.exit.springSpec)
    }

    private func ensurePanel(_ slot: inout JadeMenuPanel?) -> JadeMenuPanel {
        if let existing = slot { return existing }
        let created = JadeMenuPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.minSize = .zero
        created.ignoresMouseEvents = false
        created.becomesKeyOnlyIfNeeded = true
        created.acceptsMouseMovedEvents = true
        // Must stay false so context menus triggered on non-activating panels (Golden Weft / Weave Island)
        // remain visible while another app is active (`MT-20`). Dismissal is handled by mouse/app monitors.
        created.hidesOnDeactivate = false
        created.level = .popUpMenu
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        slot = created
        return created
    }

    private func installMonitors(for window: NSWindow?, fromMenuBar: Bool) {
        removeMonitors()
        let generation = presentationGeneration

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self, self.isVisible else { return event }
            if event.window === self.panel {
                if self.activeRootCalloutLocalRect.isEmpty || self.activeRootCalloutLocalRect.contains(event.locationInWindow) {
                    return event
                }
                self.dismiss()
                return event
            }
            if event.window === self.submenuPanel {
                if self.activeSubmenuCalloutLocalRect.isEmpty || self.activeSubmenuCalloutLocalRect.contains(event.locationInWindow) {
                    return event
                }
                self.dismiss()
                return event
            }
            let clickInTrigger = self.isEventInsideTrigger(event)
            self.dismiss()
            return clickInTrigger && event.type == .leftMouseDown ? nil : event
        }

        // A menu-bar click can open the panel while a different application is active.
        if fromMenuBar || window?.styleMask.contains(.nonactivatingPanel) == true {
            globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.presentationGeneration == generation else { return }
                    self.dismiss()
                }
            }
        }

        localScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, self.isVisible else { return event }
            if event.window !== self.panel && event.window !== self.submenuPanel {
                self.dismiss()
            }
            return event
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            return self.handleKeyDown(event)
        }

        if let keyWindow = fromMenuBar ? panel : window {
            resignWindowObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: keyWindow,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.presentationGeneration == generation else { return }
                    self.dismiss()
                }
            }
        }

        resignAppObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.presentationGeneration == generation else { return }
                self.dismiss()
            }
        }
    }

    private func isEventInsideTrigger(_ event: NSEvent) -> Bool {
        guard let trigger = activeTriggerView,
              let triggerWindow = trigger.window,
              event.window === triggerWindow else {
            return false
        }
        let point = trigger.convert(event.locationInWindow, from: nil)
        return trigger.bounds.contains(point)
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        let submenuActive = !(submenuPanel?.isVisible ?? false) ? false : !currentSubmenuEntries.isEmpty
        switch event.keyCode {
        case 53: // Escape
            if submenuActive {
                dismissSubmenu()
            } else {
                dismiss()
            }
            return nil
        case 125: // Down Arrow
            if submenuActive {
                submenuHighlight.highlightedID = JadeMenuPlacement.nextFocusableID(
                    in: currentSubmenuEntries,
                    current: submenuHighlight.highlightedID,
                    step: 1
                )
            } else {
                rootHighlight.highlightedID = JadeMenuPlacement.nextFocusableID(
                    in: currentEntries,
                    current: rootHighlight.highlightedID,
                    step: 1
                )
            }
            return nil
        case 126: // Up Arrow
            if submenuActive {
                submenuHighlight.highlightedID = JadeMenuPlacement.nextFocusableID(
                    in: currentSubmenuEntries,
                    current: submenuHighlight.highlightedID,
                    step: -1
                )
            } else {
                rootHighlight.highlightedID = JadeMenuPlacement.nextFocusableID(
                    in: currentEntries,
                    current: rootHighlight.highlightedID,
                    step: -1
                )
            }
            return nil
        case 124: // Right Arrow -> open submenu if highlighted
            if !submenuActive,
               let id = rootHighlight.highlightedID,
               let idx = currentEntries.firstIndex(where: { $0.id == id }),
               case let .submenu(_, _, isEnabled, children) = currentEntries[idx].kind,
               isEnabled, !children.isEmpty {
                rootHighlight.activeSubmenuID = id
                presentSubmenu(
                    id: id,
                    rowOffset: JadeMenuPlacement.estimateRowOffset(in: currentEntries, at: idx) + rootHighlight.viewportOffset,
                    children: children
                )
                submenuHighlight.highlightedID = JadeMenuPlacement.nextFocusableID(
                    in: children,
                    current: nil,
                    step: 1
                )
                return nil
            }
            return nil
        case 123: // Left Arrow -> close submenu
            if submenuActive {
                dismissSubmenu()
            }
            return nil
        case 36, 76, 49: // Return, Enter, Space
            if submenuActive,
               let id = submenuHighlight.highlightedID,
               let entry = currentSubmenuEntries.first(where: { $0.id == id }),
               case let .action(_, _, _, _, _, isEnabled, action) = entry.kind,
               isEnabled {
                dismiss()
                action()
                return nil
            }
            if let id = rootHighlight.highlightedID,
               let idx = currentEntries.firstIndex(where: { $0.id == id }) {
                switch currentEntries[idx].kind {
                case let .action(_, _, _, _, _, isEnabled, action) where isEnabled:
                    dismiss()
                    action()
                case let .submenu(_, _, isEnabled, children) where isEnabled && !children.isEmpty:
                    rootHighlight.activeSubmenuID = id
                    presentSubmenu(
                        id: id,
                        rowOffset: JadeMenuPlacement.estimateRowOffset(in: currentEntries, at: idx) + rootHighlight.viewportOffset,
                        children: children
                    )
                    submenuHighlight.highlightedID = JadeMenuPlacement.nextFocusableID(
                        in: children,
                        current: nil,
                        step: 1
                    )
                default:
                    break
                }
            }
            return nil
        default:
            return event
        }
    }

    private func removeMonitors() {
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        if let localScrollMonitor {
            NSEvent.removeMonitor(localScrollMonitor)
            self.localScrollMonitor = nil
        }
        if let resignWindowObserver {
            NotificationCenter.default.removeObserver(resignWindowObserver)
            self.resignWindowObserver = nil
        }
        if let resignAppObserver {
            NotificationCenter.default.removeObserver(resignAppObserver)
            self.resignAppObserver = nil
        }
    }
}

