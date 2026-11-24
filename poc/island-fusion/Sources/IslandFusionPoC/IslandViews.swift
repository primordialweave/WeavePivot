import FusionDomain
import SwiftUI

/// One outline for every state: concave ears flush with the screen top, rounded bottom.
struct NotchIslandShape: Shape {
    var midX: CGFloat
    var width: CGFloat
    var height: CGFloat
    var ear: CGFloat
    var bottom: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(width, height), AnimatablePair(ear, bottom)) }
        set {
            width = newValue.first.first
            height = newValue.first.second
            ear = newValue.second.first
            bottom = newValue.second.second
        }
    }

    var bodyRect: CGRect { CGRect(x: midX - width / 2, y: 0, width: width, height: height) }

    func path(in rect: CGRect) -> Path {
        let minX = midX - width / 2
        let maxX = midX + width / 2
        let corner = max(0, min(bottom, height / 2, width / 2))
        let flare = max(0, min(ear, height))
        var path = Path()
        path.move(to: CGPoint(x: minX - flare, y: 0))
        if flare > 0 { path.addQuadCurve(to: CGPoint(x: minX, y: flare), control: CGPoint(x: minX, y: 0)) }
        path.addLine(to: CGPoint(x: minX, y: height - corner))
        path.addQuadCurve(to: CGPoint(x: minX + corner, y: height), control: CGPoint(x: minX, y: height))
        path.addLine(to: CGPoint(x: maxX - corner, y: height))
        path.addQuadCurve(to: CGPoint(x: maxX, y: height - corner), control: CGPoint(x: maxX, y: height))
        path.addLine(to: CGPoint(x: maxX, y: flare))
        if flare > 0 { path.addQuadCurve(to: CGPoint(x: maxX + flare, y: 0), control: CGPoint(x: maxX, y: 0)) }
        path.closeSubpath()
        return path
    }
}

/// SIG-01. Blur then alpha-threshold the outline so it reads as ink soaking outward.
struct InkIslandBackground: View, Animatable {
    var shape: NotchIslandShape
    var bloom: CGFloat
    let neck: CGFloat
    let canvasHeight: CGFloat
    let reduceMotion: Bool
    let reduceTransparency: Bool
    /// Opt-in experiment only (`--async-ink`). Rasterising this mask off the main thread
    /// shortened main-thread passes but crashed with heap corruption inside SwiftUI.
    var asynchronous = false

    nonisolated var animatableData: NotchIslandShape.AnimatableData {
        get { shape.animatableData }
        set { shape.animatableData = newValue }
    }

    var body: some View {
        // Pure black over the hardware notch, melting into obsidian jade below it.
        // A notch-free capsule has no collar and is obsidian throughout.
        let body = Palette.obsidian(opaque: reduceTransparency)
        let deep = Palette.obsidianDeep(opaque: reduceTransparency)
        let fill = LinearGradient(stops: neck > 0 ? [
            .init(color: .black, location: 0),
            .init(color: .black, location: neck / canvasHeight),
            .init(color: body, location: (neck + 27) / canvasHeight),
            .init(color: deep, location: 1)
        ] : [.init(color: body, location: 0), .init(color: deep, location: 1)],
        startPoint: .top, endPoint: .bottom)
        ZStack {
            Rectangle().fill(fill)
                // Gradients are dithered, so a gradient stop is not exactly #000000.
                // The collar over the hardware notch is a solid fill (ADR-015).
                .overlay(alignment: .top) { Color.black.frame(height: neck) }
                .mask { inkMask }
            shape.stroke(Palette.jade.opacity(0.5), lineWidth: 1)
                .mask(alignment: .top) {
                    Rectangle().padding(.top, neck + 1)
                }
                .opacity(Double(1 - min(max(bloom, 0), 1)))
        }
        .accessibilityHidden(true)
    }

    /// The blurred canvas exists only while ink is spreading. Redrawing a canvas on every
    /// frame of a collapse or a settled growth held the main thread for 100 ms and more
    /// once AppKit-backed content was on screen (frame probe); a plain shape does not.
    @ViewBuilder
    private var inkMask: some View {
        let blur = InkBloom.blurRadius(amount: bloom, reduceMotion: reduceMotion)
        let _ = InkTrace.shared.evaluated(width: shape.width)
        if blur > 0.05 {
            Canvas(rendersAsynchronously: asynchronous) { context, size in
                InkTrace.shared.drew(blur: blur)
                let outline = shape.path(in: CGRect(origin: .zero, size: size))
                // Ink only spreads below the collar. Its source starts one blur radius lower,
                // so the spread tapers to nothing at the collar instead of stepping out.
                let guardBand = neck > 0 ? blur : 0
                var wet = context
                wet.clip(to: Path(CGRect(x: 0, y: neck, width: size.width, height: max(0, size.height - neck))))
                wet.drawLayer { layer in
                    layer.addFilter(.alphaThreshold(min: Double(InkBloom.alphaThreshold(amount: bloom)), color: .black))
                    layer.addFilter(.blur(radius: blur))
                    layer.drawLayer { ink in
                        ink.clip(to: Path(CGRect(x: 0, y: neck + guardBand, width: size.width,
                                                 height: max(0, size.height - neck - guardBand))))
                        ink.fill(outline, with: .color(.black))
                        for drop in InkBloom.drops(body: shape.bodyRect, neckHeight: neck, amount: bloom) {
                            ink.fill(Path(ellipseIn: drop), with: .color(.black))
                        }
                    }
                }
                // The settled outline, and always the hard-edged collar over the hardware notch.
                context.fill(outline, with: .color(.black))
            }
            // Swapped in and out at once; a cross-fade here would wash the bloom out.
            .transition(.identity)
        } else {
            shape.fill(.black).transition(.identity)
        }
    }
}

struct IslandRootView: View {
    let model: IslandModel
    let actions: IslandActions

    var body: some View {
        let layout = model.layout
        let shape = NotchIslandShape(midX: layout.islandRect.midX, width: layout.islandRect.width,
                                     height: layout.islandRect.height, ear: layout.earRadius,
                                     bottom: layout.bottomRadius)
        ZStack(alignment: .topLeading) {
            background(shape: shape, layout: layout)
                .contentShape(shape)
                .onTapGesture { actions.tap() }
            if !model.contentHidden {
                ZStack {
                    IslandContent(model: model, actions: actions)
                        .frame(width: layout.islandRect.width, height: layout.islandRect.height, alignment: .top)
                        .position(x: layout.islandRect.midX, y: layout.islandRect.height / 2)
                }
                .frame(width: layout.canvasFrame.width, height: layout.canvasFrame.height)
                // The exact outline, never the swollen one: content stays out of the bloom.
                .clipShape(shape)
                // With reduced motion nothing travels; the content swaps in place.
                .transaction { if model.reduceMotion { $0.animation = nil } }
            }
        }
        .frame(width: layout.canvasFrame.width, height: layout.canvasFrame.height, alignment: .topLeading)
        .foregroundStyle(Palette.text)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private func background(shape: NotchIslandShape, layout: IslandLayout) -> some View {
        if let fixed = model.fixedBloom {
            ink(shape: shape, layout: layout, bloom: fixed)
        } else if model.reduceMotion {
            // No bloom and no travelling outline: the old body dissolves into the new one.
            ink(shape: shape, layout: layout, bloom: 0)
                .id(layout.state)
                .transition(.opacity)
        } else {
            // Only the outline is redrawn per frame; the content tree stays outside this closure.
            KeyframeAnimator(initialValue: CGFloat(0), trigger: model.bloomTrigger) { amount in
                ink(shape: shape, layout: layout, bloom: amount)
            } keyframes: { _ in
                KeyframeTrack {
                    MoveKeyframe(CGFloat(1))
                    CubicKeyframe(CGFloat(0), duration: max(model.bloomDuration, 0.001))
                }
            }
        }
    }

    private func ink(shape: NotchIslandShape, layout: IslandLayout, bloom: CGFloat) -> InkIslandBackground {
        InkIslandBackground(shape: shape, bloom: bloom, neck: layout.neckHeight,
                            canvasHeight: layout.canvasFrame.height,
                            reduceMotion: model.reduceMotion, reduceTransparency: model.reduceTransparency,
                            asynchronous: model.fixedBloom == nil && model.asyncInk)
    }
}

struct IslandContent: View {
    let model: IslandModel
    let actions: IslandActions

    var body: some View {
        let layout = model.layout
        VStack(spacing: 0) {
            if layout.neckHeight > 0 {
                WingRow(gap: layout.cameraExclusion?.width ?? 0, height: layout.neckHeight,
                        left: { leftWing }, right: { rightWing })
            }
            Group {
                if model.context.keyboardActive {
                    SearchPane(model: model, actions: actions)
                } else {
                    switch model.context.state {
                    case .dormant, .awake: capsuleLabel(layout)
                    case .compact: CompactActions(actions: actions)
                    case .result: capsuleLabel(layout)
                    case .expanded: ExpandedPane(actions: actions)
                    case .error: ErrorPane(actions: actions)
                    }
                }
            }
            .transition(arrival)
            Spacer(minLength: 0)
        }
        .animation(.easeOut(duration: InkBloom.reducedMotionFade), value: model.context)
    }

    /// New content waits for the outline to settle, then fades in. Content that
    /// persists across a growth, such as the search field, is never touched.
    private var arrival: AnyTransition {
        let wait = model.reduceMotion ? 0 : model.bloomDuration * 0.6
        return .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: InkBloom.reducedMotionFade).delay(wait)),
            removal: .opacity.animation(.easeOut(duration: 0.06)))
    }

    /// Notch-free capsules have no wings, so the short states carry a one-line label.
    @ViewBuilder
    private func capsuleLabel(_ layout: IslandLayout) -> some View {
        if layout.neckHeight == 0 {
            HStack(spacing: 6) {
                Circle().fill(Palette.jade).frame(width: 6, height: 6)
                Text(model.context.state == .result ? model.resultText : T.s("织岛", "Island"))
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .frame(height: 28)
        }
    }

    @ViewBuilder
    private var leftWing: some View {
        switch model.context.state {
        case .dormant: EmptyView()
        case .awake:
            Circle().strokeBorder(Palette.jade, lineWidth: 1.5).frame(width: 10, height: 10)
        case .compact, .expanded:
            Label(model.context.keyboardActive ? T.s("织岛检索", "Island search") : T.s("织岛", "Island"),
                  systemImage: "circle.hexagongrid")
                .font(.system(size: 11, weight: .semibold))
        case .result:
            Label(model.resultText, systemImage: "checkmark.circle.fill")
                .font(.system(size: 11, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .lineLimit(1)
        case .error:
            Label(T.s("权限未就绪", "Permission needed"), systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.warning)
        }
    }

    @ViewBuilder
    private var rightWing: some View {
        switch model.context.state {
        case .dormant: EmptyView()
        case .awake:
            Circle().fill(Palette.jade).frame(width: 5, height: 5)
        case .compact, .expanded:
            HStack(spacing: 6) {
                if model.mist {
                    Label(T.s("雾隐", "Mist"), systemImage: "eye.slash")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Palette.jade)
                }
                if model.context.holdsKey { escapeHint }
            }
        case .result:
            RoundedRectangle(cornerRadius: 4).fill(Palette.jade.opacity(0.7)).frame(width: 22, height: 16)
        case .error:
            if model.context.holdsKey { escapeHint }
        }
    }

    private var escapeHint: some View {
        Text("esc").font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(Palette.secondary)
    }
}

struct WingRow<Left: View, Right: View>: View {
    let gap: CGFloat
    let height: CGFloat
    @ViewBuilder let left: () -> Left
    @ViewBuilder let right: () -> Right

    var body: some View {
        HStack(spacing: 0) {
            // Clipped: a label wider than the room it has mid-growth must not reach the cutout.
            left().frame(maxWidth: .infinity, alignment: .leading).clipped().padding(.leading, 12)
            // Camera exclusion: nothing is ever laid out under the hardware cutout.
            Color.clear.frame(width: gap)
            right().frame(maxWidth: .infinity, alignment: .trailing).clipped().padding(.trailing, 12)
        }
        .frame(height: height)
    }
}

struct CompactActions: View {
    let actions: IslandActions

    var body: some View {
        HStack(spacing: 8) {
            chip(T.s("剪贴板", "Clipboard"), "doc.on.clipboard", "⇧⌘V") {}
            chip(T.s("区域截图", "Capture"), "viewfinder", "⇧⌘6") { actions.capture() }
            chip(T.s("收入织台", "To Desk"), "tray.and.arrow.down", nil) { actions.collect() }
            Spacer(minLength: 0)
            Button { actions.tap() } label: { Image(systemName: "chevron.down").frame(width: 28, height: 28) }
                .buttonStyle(.plain)
                .accessibilityLabel(T.s("完整展开", "Expand"))
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
    }

    private func chip(_ title: String, _ symbol: String, _ keys: String?, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                Text(title)
                if let keys { Text(keys).foregroundStyle(Palette.secondary).font(.system(size: 10, design: .monospaced)) }
            }
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct ExpandedPane: View {
    let actions: IslandActions

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                tile(T.s("剪贴板", "Clipboard"), "doc.on.clipboard", "⇧⌘V") {}
                tile(T.s("区域截图", "Capture"), "viewfinder", "⇧⌘6") { actions.capture() }
                tile(T.s("收入织台", "To Desk"), "tray.and.arrow.down", nil) { actions.collect() }
                tile(T.s("打开织台", "Open Desk"), "square.grid.2x2", nil) {}
            }
            .frame(height: 72)
            HStack(spacing: 10) {
                ForEach(SampleData.items.filter { $0.group == .desk }) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                        Text("\(item.kindLabel) · \(item.timeLabel)").font(.system(size: 10)).foregroundStyle(Palette.secondary).lineLimit(1)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .frame(height: 64)
            // Drop slot. Drag and drop is not wired in this experiment.
            Image(systemName: "arrow.down.to.line")
                .font(.system(size: 13))
                .foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.jade.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                .accessibilityLabel(T.s("拖放槽", "Drop slot"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func tile(_ title: String, _ symbol: String, _ keys: String?, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(Palette.jade)
                    Spacer(minLength: 0)
                    if let keys { Text(keys).font(.system(size: 10, design: .monospaced)).foregroundStyle(Palette.secondary) }
                }
                Spacer(minLength: 0)
                Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

struct ErrorPane: View {
    let actions: IslandActions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Synthetic failure: no permission is requested or changed.
            Text(T.s("屏幕录制权限尚未开启，区域截图已取消（模拟）", "Screen recording is off, so the capture was cancelled (simulated)"))
                .font(.system(size: 13, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(T.s("关闭", "Dismiss")) { actions.dismissError() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(Palette.jade.opacity(0.9), in: Capsule())
                    .foregroundStyle(.black)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

/// SIG-03. One view for compact and expanded so the field keeps focus while the island grows.
struct SearchPane: View {
    let model: IslandModel
    let actions: IslandActions
    @FocusState private var focused: Bool

    /// `ImageRenderer` cannot draw AppKit-backed controls, so offscreen renders use stand-ins.
    private var offscreen: Bool { model.fixedBloom != nil }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.secondary)
                if offscreen {
                    Text(model.queryText).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    TextField("", text: Binding(get: { model.queryText }, set: { actions.query($0) }),
                              prompt: Text(T.s("搜索剪贴板、织台与命令", "Search clipboard, Desk and commands")))
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .focused($focused)
                        .accessibilityLabel(T.s("织岛检索", "Island search"))
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(.white.opacity(0.08), in: Capsule())
            .padding(.horizontal, 14)
            .frame(height: 38)
            if model.context.state == .expanded {
                if offscreen {
                    rows.padding(.horizontal, 12).frame(maxHeight: 166, alignment: .top).clipped()
                } else {
                    ScrollViewReader { proxy in
                        ScrollView { rows.padding(.horizontal, 12) }
                            .frame(maxHeight: 166)
                            .onChange(of: model.selection) {
                                if model.hits.indices.contains(model.selection) { proxy.scrollTo(model.hits[model.selection].id) }
                            }
                    }
                }
            }
        }
        .onAppear { focused = true }
        .onChange(of: model.focusToken) { focused = true }
    }

    private var rows: some View {
        VStack(spacing: 2) {
            ForEach(Array(model.hits.enumerated()), id: \.element.id) { index, hit in
                Button { actions.choose(index) } label: { row(hit, selected: index == model.selection) }
                    .buttonStyle(.plain)
                    .id(hit.id)
            }
        }
    }

    private func row(_ hit: SearchHit, selected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol(hit.group)).frame(width: 16).foregroundStyle(Palette.jade)
            Text(hit.display).font(.system(size: 12)).lineLimit(1)
            Spacer(minLength: 8)
            Text(hit.detail).font(.system(size: 10)).foregroundStyle(Palette.secondary).lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(selected ? Palette.jade.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Palette.jade.opacity(0.7) : .clear, lineWidth: 1))
        .contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func symbol(_ group: SearchGroup) -> String {
        switch group {
        case .clipboard: return "doc.on.clipboard"
        case .desk: return "square.grid.2x2"
        case .command: return "command"
        }
    }
}
