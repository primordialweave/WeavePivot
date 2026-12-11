import SwiftUI

/// Vertical scrolling with a Jade track and thumb. ScrollView retains wheel, keyboard,
/// accessibility, and ScrollViewReader behavior.
public struct JadeScrollViewport<Content: View>: View {
    @State private var position = ScrollPosition(edge: .top)
    @State private var metrics = JadeScrollMetrics(viewport: 0, content: 0, offset: 0)
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        ScrollView {
            content.padding(.trailing, 9)
        }
        .scrollIndicators(.hidden)
        .scrollPosition($position)
        .onScrollGeometryChange(for: JadeScrollMetrics.self) { geometry in
            let insets = geometry.contentInsets
            return JadeScrollMetrics(
                viewport: geometry.containerSize.height,
                content: geometry.contentSize.height + insets.top + insets.bottom,
                offset: geometry.contentOffset.y + insets.top
            )
        } action: { _, newMetrics in
            metrics = newMetrics
        }
        .overlay(alignment: .trailing) {
            if metrics.maximumOffset > 0 {
                JadeScrollThumb(metrics: metrics) { fraction in
                    position.scrollTo(y: metrics.offset(at: fraction))
                }
                .padding(.vertical, 4)
                .accessibilityHidden(true)
            }
        }
    }
}

struct JadeScrollMetrics: Equatable {
    let viewport: CGFloat
    let content: CGFloat
    let offset: CGFloat

    var maximumOffset: CGFloat {
        guard viewport > 0, content.isFinite, viewport.isFinite else { return 0 }
        return max(0, content - viewport)
    }

    var fraction: CGFloat {
        guard maximumOffset > 0, offset.isFinite else { return 0 }
        return min(1, max(0, offset / maximumOffset))
    }

    func thumbLength(for trackLength: CGFloat) -> CGFloat {
        guard maximumOffset > 0, trackLength > 0, trackLength.isFinite else { return 0 }
        return min(trackLength, max(18, trackLength * viewport / content))
    }

    func offset(at fraction: CGFloat) -> CGFloat {
        guard fraction.isFinite else { return 0 }
        return maximumOffset * min(1, max(0, fraction))
    }
}

private struct JadeScrollThumb: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accent
    @State private var dragStart: CGFloat?
    let metrics: JadeScrollMetrics
    let onSeek: (CGFloat) -> Void

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let thumbHeight = metrics.thumbLength(for: height)
            let travel = max(0, height - thumbHeight)
            ZStack(alignment: .top) {
                Capsule()
                    .fill(JadePalette.secondaryInk.opacity(0.16))
                    .frame(width: 3)
                    .allowsHitTesting(false)

                Capsule()
                    .fill(accent.resolvedSpec(for: colorScheme).crown.opacity(dragStart == nil ? 0.8 : 1))
                    .frame(width: 4, height: thumbHeight)
                    .frame(width: 14)
                    .contentShape(Rectangle())
                    .offset(y: travel * metrics.fraction)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .global)
                            .onChanged { value in
                                guard travel > 0 else { return }
                                if dragStart == nil { dragStart = metrics.fraction }
                                onSeek((dragStart ?? metrics.fraction) + value.translation.height / travel)
                            }
                            .onEnded { _ in dragStart = nil }
                    )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: 14)
    }
}
