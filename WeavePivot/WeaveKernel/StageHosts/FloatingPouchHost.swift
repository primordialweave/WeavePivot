import AppKit
import Foundation
import SwiftUI
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Pure cursor-shake detector for summoning the 88×88 pt Floating Weave Pouch (`游离织囊`, ADR-018 #2).
/// Zero AppKit/SwiftUI dependency in the math model so gesture thresholds are deterministically testable.
public struct CursorShakeDetector: Sendable, Equatable {
    public struct Sample: Sendable, Equatable {
        public let point: CGPoint
        public let timestamp: TimeInterval

        public init(point: CGPoint, timestamp: TimeInterval) {
            self.point = point
            self.timestamp = timestamp
        }
    }

    public let windowDuration: TimeInterval
    public let minSegmentSpan: CGFloat
    public let maxSegmentSpan: CGFloat
    public let requiredReversals: Int
    public let cooldownDuration: TimeInterval

    private var anchorPoint: CGPoint?
    private var lastPoint: CGPoint?
    private var currentDirectionX: Int = 0
    private var reversalTimestamps: [TimeInterval] = []
    private var lastTriggerTime: TimeInterval = -.infinity

    public init(
        windowDuration: TimeInterval = 0.50,
        minSegmentSpan: CGFloat = 22,
        maxSegmentSpan: CGFloat = 340,
        requiredReversals: Int = 3,
        cooldownDuration: TimeInterval = 1.2
    ) {
        self.windowDuration = windowDuration
        self.minSegmentSpan = minSegmentSpan
        self.maxSegmentSpan = maxSegmentSpan
        self.requiredReversals = max(2, requiredReversals)
        self.cooldownDuration = cooldownDuration
    }

    public mutating func reset() {
        anchorPoint = nil
        lastPoint = nil
        currentDirectionX = 0
        reversalTimestamps.removeAll()
    }

    /// Feeds one pointer sample while dragging a file; returns `true` at the exact instant a shake gesture completes.
    public mutating func ingest(_ sample: Sample) -> Bool {
        if sample.timestamp - lastTriggerTime < cooldownDuration {
            return false
        }

        guard let previous = lastPoint, let anchor = anchorPoint else {
            anchorPoint = sample.point
            lastPoint = sample.point
            return false
        }

        let stepDX = sample.point.x - previous.x
        let stepDY = abs(sample.point.y - previous.y)
        lastPoint = sample.point

        // Ignore predominantly vertical motion.
        if stepDY > abs(stepDX) * 1.6 && stepDY > 18 {
            reset()
            anchorPoint = sample.point
            lastPoint = sample.point
            return false
        }

        guard abs(stepDX) >= 3 else { return false }
        let newDir = stepDX > 0 ? 1 : -1

        if currentDirectionX == 0 {
            currentDirectionX = newDir
            return false
        }

        if newDir != currentDirectionX {
            let segmentSpan = abs(previous.x - anchor.x)
            currentDirectionX = newDir
            anchorPoint = previous

            if segmentSpan >= minSegmentSpan && segmentSpan <= maxSegmentSpan {
                reversalTimestamps.append(sample.timestamp)
                reversalTimestamps.removeAll { sample.timestamp - $0 > windowDuration }
                if reversalTimestamps.count >= requiredReversals {
                    lastTriggerTime = sample.timestamp
                    reset()
                    return true
                }
            } else if segmentSpan > maxSegmentSpan {
                reversalTimestamps.removeAll()
            }
        }
        return false
    }

    /// Computes a safe screen-clamped 88×88 pt pouch frame near `pointer` without going off-screen.
    public static func pouchFrame(near pointer: CGPoint, visibleFrame: CGRect, size: CGFloat = 88) -> CGRect {
        let margin: CGFloat = 12
        let rawX = pointer.x + 20
        let rawY = pointer.y - size / 2
        let clampedX = min(max(visibleFrame.minX + margin, rawX), max(visibleFrame.minX + margin, visibleFrame.maxX - size - margin))
        let clampedY = min(max(visibleFrame.minY + margin, rawY), max(visibleFrame.minY + margin, visibleFrame.maxY - size - margin))
        return CGRect(x: clampedX.rounded(), y: clampedY.rounded(), width: size, height: size)
    }
}

/// Non-activating 88×88 pt Liquid Celadon floating drop pouch (`ADR-018 #2`).
@MainActor
final class FloatingPouchHost {
    static let pouchDimension: CGFloat = 88
    /// Outer transparent shadow & 1.06× hover-scale gutter per side so the circular drop shadow
    /// and expanded gold ring never clip against the borderless panel bounds.
    static let windowGutter: CGFloat = 22

    private(set) var isVisible = false
    private var panel: FloatingPouchPanel?
    private(set) var currentTargetFrame: CGRect = .zero
    private(set) var currentDisplayID: UInt32?
    private var isDropHovered = false
    private let localize: (String) -> String
    private let onFilesDropped: @MainActor ([URL], CGPoint, UInt32?) -> Void

    init(
        localize: @escaping (String) -> String,
        onFilesDropped: @escaping @MainActor ([URL], CGPoint, UInt32?) -> Void
    ) {
        self.localize = localize
        self.onFilesDropped = onFilesDropped
    }

    func present(
        near pointer: CGPoint,
        on screen: NSScreen?,
        displayIDOverride: UInt32? = nil,
        visibleFrameOverride: CGRect? = nil,
        presentsWindow: Bool = true
    ) {
        isVisible = true

        let visibleFrame = visibleFrameOverride
            ?? screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let targetFrame = CursorShakeDetector.pouchFrame(
            near: pointer,
            visibleFrame: visibleFrame,
            size: Self.pouchDimension
        )
        let displayID = displayIDOverride
            ?? (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        currentTargetFrame = targetFrame
        currentDisplayID = displayID

        guard presentsWindow, NSApp != nil else { return }

        let panelFrame = targetFrame.insetBy(dx: -Self.windowGutter, dy: -Self.windowGutter)

        if let existing = panel {
            existing.setFrame(panelFrame, display: true)
            existing.orderFrontRegardless()
            return
        }

        let created = FloatingPouchPanel(
            frame: panelFrame,
            localize: localize,
            onHoverChanged: { [weak self] hovered in
                self?.isDropHovered = hovered
            },
            onFilesDropped: { [weak self] urls in
                self?.handleDroppedFiles(urls) ?? false
            }
        )
        panel = created
        created.orderFrontRegardless()
    }

    @discardableResult
    func handleDroppedFiles(_ urls: [URL]) -> Bool {
        guard isVisible, !urls.isEmpty else { return false }
        let frame = panel?.frame ?? currentTargetFrame
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let resolvedDisplayID = currentDisplayID
        dismiss()
        onFilesDropped(urls, center, resolvedDisplayID)
        return true
    }

    func dismiss() {
        isVisible = false
        isDropHovered = false
        currentTargetFrame = .zero
        currentDisplayID = nil
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
    }
}

private final class FloatingPouchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(
        frame: CGRect,
        localize: @escaping (String) -> String,
        onHoverChanged: @escaping @MainActor (Bool) -> Void,
        onFilesDropped: @escaping @MainActor ([URL]) -> Bool
    ) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isReleasedWhenClosed = false

        let dropView = FloatingPouchDropView(
            frame: CGRect(origin: .zero, size: frame.size),
            localize: localize,
            onHoverChanged: onHoverChanged,
            onFilesDropped: onFilesDropped
        )
        contentView = dropView
    }
}

private final class FloatingPouchDropView: NSView {
    private let localize: (String) -> String
    private let onHoverChanged: @MainActor (Bool) -> Void
    private let onFilesDropped: @MainActor ([URL]) -> Bool
    private let hostingView: NSHostingView<FloatingPouchBadgeView>
    private var isTargeted = false

    init(
        frame: CGRect,
        localize: @escaping (String) -> String,
        onHoverChanged: @escaping @MainActor (Bool) -> Void,
        onFilesDropped: @escaping @MainActor ([URL]) -> Bool
    ) {
        self.localize = localize
        self.onHoverChanged = onHoverChanged
        self.onFilesDropped = onFilesDropped
        self.hostingView = JadeFirstMouseHostingView(rootView: FloatingPouchBadgeView(isTargeted: false, title: localize("island.action.desk")))
        super.init(frame: frame)
        hostingView.frame = bounds
        hostingView.autoresizingMask = [.width, .height]
        addSubview(hostingView)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let hasFiles = sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        guard hasFiles else { return [] }
        updateTargetState(true)
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        updateTargetState(false)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        updateTargetState(false)
        let objects = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !objects.isEmpty else { return false }
        return onFilesDropped(objects)
    }

    private func updateTargetState(_ targeted: Bool) {
        isTargeted = targeted
        onHoverChanged(targeted)
        hostingView.rootView = FloatingPouchBadgeView(isTargeted: targeted, title: localize("island.action.desk"))
    }
}

private struct FloatingPouchBadgeView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    let isTargeted: Bool
    let title: String

    private static let obsidianTop = Color(red: 20.0 / 255.0, green: 20.0 / 255.0, blue: 26.0 / 255.0)
    private static let obsidianBottom = Color(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 14.0 / 255.0)
    private static let champagneGold = Color(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0)
    private static let burnishedGold = Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0)

    var body: some View {
        VStack(spacing: 6) {
            JadeIcon(
                name: .desk,
                size: 28,
                style: .duoJade,
                material: .obsidianGold,
                active: isTargeted
            )
            .scaleEffect(isTargeted ? 1.08 : 1.0)

            Text(title)
                .font(JadeTypography.islandCompact.weight(.semibold))
                .foregroundStyle(Color(red: 245.0 / 255.0, green: 239.0 / 255.0, blue: 228.0 / 255.0))
                .lineLimit(1)
        }
        .frame(width: 88, height: 88)
        .background(
            Circle().fill(
                LinearGradient(
                    colors: [Self.obsidianTop, Self.obsidianBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        )
        .overlay(
            Circle().fill(Self.burnishedGold.opacity(isTargeted ? 0.18 : 0))
        )
        .overlay(
            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: isTargeted
                            ? [Self.champagneGold, Self.burnishedGold]
                            : [Self.champagneGold.opacity(0.45), Self.burnishedGold.opacity(0.20)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: isTargeted ? 2.4 : 1.0
                )
        )
        .shadow(
            color: (isTargeted ? Self.burnishedGold : Color.black).opacity(isTargeted ? 0.42 : 0.36),
            radius: isTargeted ? 14 : 9,
            y: 4
        )
        .scaleEffect(appeared ? (isTargeted ? 1.06 : 1.0) : 0.90)
        .opacity(appeared ? 1.0 : 0.0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(
            JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion),
            value: isTargeted
        )
        .onAppear {
            if let enter = JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion) {
                withAnimation(enter) {
                    appeared = true
                }
            } else {
                appeared = true
            }
        }
    }
}
