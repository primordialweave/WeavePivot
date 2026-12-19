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

    /// Flattens nested second-level (or deeper) `.submenu` entries into inline `.section` groups
    /// so submenus never render inert disclosure chevrons under a two-panel menu hierarchy.
    static func flattenedSubmenuEntries(
        _ entries: [JadeMenuEntry],
        parentEnabled: Bool = true
    ) -> [JadeMenuEntry] {
        var result: [JadeMenuEntry] = []
        for entry in entries {
            switch entry.kind {
            case let .submenu(title, _, isEnabled, children):
                let groupEnabled = parentEnabled && isEnabled
                let nested = flattenedSubmenuEntries(children, parentEnabled: groupEnabled)
                guard !nested.isEmpty else { continue }
                if let last = result.last, case .divider = last.kind {
                    // Previous entry already separates this section.
                } else if !result.isEmpty {
                    result.append(JadeMenuEntry(id: "\(entry.id):sep", kind: .divider))
                }
                result.append(JadeMenuEntry(id: "\(entry.id):hdr", kind: .section(title)))
                result.append(contentsOf: nested)
            case let .action(title, icon, shortcut, role, isSelected, _, action):
                if parentEnabled {
                    result.append(entry)
                } else {
                    result.append(
                        JadeMenuEntry(
                            id: entry.id,
                            kind: .action(
                                title: title,
                                icon: icon,
                                shortcut: shortcut,
                                role: role,
                                isSelected: isSelected,
                                isEnabled: false,
                                action: action
                            )
                        )
                    )
                }
            case .divider, .section:
                result.append(entry)
            }
        }
        return result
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

    private var activeHighlightID: String? {
        let candidate = highlight.highlightedID ?? highlight.activeSubmenuID
        guard let candidate else { return nil }
        return entries.contains(where: { $0.id == candidate && $0.isFocusable }) ? candidate : nil
    }

    private func isDestructiveEntry(id: String) -> Bool {
        guard let entry = entries.first(where: { $0.id == id }) else { return false }
        if case let .action(_, _, _, role, _, _, _) = entry.kind {
            return role == .destructive
        }
        return false
    }

    private var entryRows: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                entryRow(entry, index: index)
            }
        }
        .jadeGlidingSelectionRail(
            selection: activeHighlightID,
            in: "jade-menu-rail",
            animation: JadeMotion.interactive,
            fadeAnimation: JadeMotion.hover
        ) { id in
            rowHighlightBackground(isHighlighted: true, isDestructive: isDestructiveEntry(id: id))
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
                .contentShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            }
            .jadeGlidingSelectionItem(entry.id, in: "jade-menu-rail")
            .buttonStyle(.plain)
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
                .contentShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            }
            .jadeGlidingSelectionItem(entry.id, in: "jade-menu-rail")
            .buttonStyle(.plain)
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
