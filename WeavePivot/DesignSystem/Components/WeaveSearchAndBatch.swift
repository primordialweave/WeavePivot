import Foundation
import SwiftUI

/// Pure 150 ms debouncer for `WeaveSearchField` & `SIG-03` (DESIGN_SYSTEM.md section 8, item 3).
@MainActor
public final class WeaveSearchDebouncer {
    public let delayNanoseconds: UInt64
    private var pendingTask: Task<Void, Never>?
    private var latestGeneration: UInt64 = 0
    public private(set) var committedQuery: String = ""

    public init(delayMilliseconds: UInt64 = 150) {
        self.delayNanoseconds = delayMilliseconds * 1_000_000
    }

    deinit {
        pendingTask?.cancel()
    }

    public func submit(_ query: String, onCommit: @escaping @MainActor (String) -> Void) {
        pendingTask?.cancel()
        latestGeneration &+= 1
        let expected = latestGeneration
        if delayNanoseconds == 0 {
            committedQuery = query
            onCommit(query)
            return
        }
        pendingTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: self?.delayNanoseconds ?? 0)
            guard !Task.isCancelled, let self, self.latestGeneration == expected else { return }
            self.committedQuery = query
            onCommit(query)
        }
    }

    public func flushImmediately(_ query: String, onCommit: @escaping @MainActor (String) -> Void) {
        pendingTask?.cancel()
        latestGeneration &+= 1
        committedQuery = query
        onCommit(query)
    }

    public func cancel() {
        pendingTask?.cancel()
        latestGeneration &+= 1
    }
}

/// Layer 1 floating Liquid Glass search capsule (DESIGN_SYSTEM.md section 8, item 3).
public struct WeaveSearchField: View {
    @Binding private var query: String
    private let placeholder: String
    private let clearAccessibilityLabel: String
    private let noResultsMessage: String?
    private let externalFocus: FocusState<Bool>.Binding?
    private let onDebouncedChange: @MainActor (String) -> Void

    @FocusState private var localFocused: Bool
    @State private var debouncer = WeaveSearchDebouncer()

    public init(
        query: Binding<String>,
        placeholder: String,
        clearAccessibilityLabel: String,
        noResultsMessage: String? = nil,
        focus: FocusState<Bool>.Binding? = nil,
        onDebouncedChange: @escaping @MainActor (String) -> Void = { _ in }
    ) {
        self._query = query
        self.placeholder = placeholder
        self.clearAccessibilityLabel = clearAccessibilityLabel
        self.noResultsMessage = noResultsMessage
        self.externalFocus = focus
        self.onDebouncedChange = onDebouncedChange
    }

    private var isFocusedBinding: FocusState<Bool>.Binding {
        externalFocus ?? $localFocused
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.xxs.rawValue)) {
            HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                WeaveIcons.system(.clipboardSearch)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(WeaveColorToken.textSecondary.color)

                TextField(placeholder, text: $query)
                    .textFieldStyle(.plain)
                    .font(WeaveTypography.body.font)
                    .foregroundStyle(WeaveColorToken.textPrimary.color)
                    .focused(isFocusedBinding)
                    .onChange(of: query) { _, newValue in
                        if newValue.isEmpty {
                            debouncer.flushImmediately("", onCommit: onDebouncedChange)
                        } else {
                            debouncer.submit(newValue, onCommit: onDebouncedChange)
                        }
                    }

                if !query.isEmpty {
                    Button {
                        query = ""
                        debouncer.flushImmediately("", onCommit: onDebouncedChange)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(WeaveColorToken.textSecondary.color)
                    }
                    .buttonStyle(.plain)
                    .frame(minWidth: 24, minHeight: 24)
                    .accessibilityLabel(clearAccessibilityLabel)
                }
            }
            .padding(.horizontal, CGFloat(WeaveSpacing.sm.rawValue))
            .frame(minHeight: 32)
            .weaveGlassSurface(in: Capsule(), tinted: false, interactive: true)
            .overlay(
                Capsule().strokeBorder(
                    (externalFocus?.wrappedValue ?? localFocused)
                        ? WeaveColorToken.borderJadeFocus.color
                        : Color.clear,
                    lineWidth: 2
                )
            )

            if let noResultsMessage, !query.isEmpty {
                Text(noResultsMessage)
                    .font(WeaveTypography.caption.font)
                    .foregroundStyle(WeaveColorToken.textSecondary.color)
                    .padding(.horizontal, CGFloat(WeaveSpacing.xs.rawValue))
            }
        }
    }
}

public struct BatchActionItem: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let systemIcon: WeaveSystemIcon
    public let variant: JadeButton.Variant
    public let action: @MainActor () -> Void

    public init(
        id: String,
        title: String,
        systemIcon: WeaveSystemIcon,
        variant: JadeButton.Variant = .secondary,
        action: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.title = title
        self.systemIcon = systemIcon
        self.variant = variant
        self.action = action
    }
}

/// Layer 1 bottom floating Liquid Glass batch action island (`radius.lg = 24 pt`, item 6).
public struct BatchActionBar: View {
    private let selectedCount: Int
    private let selectedLabel: String
    private let actions: [BatchActionItem]

    public init(
        selectedCount: Int,
        selectedLabel: String,
        actions: [BatchActionItem]
    ) {
        self.selectedCount = selectedCount
        self.selectedLabel = selectedLabel
        self.actions = actions
    }

    public var body: some View {
        if selectedCount > 0 {
            WeaveGlassGroup(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
                HStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
                    Text(selectedLabel)
                        .font(WeaveTypography.caption.monospacedDigitFont.weight(.medium))
                        .foregroundStyle(WeaveColorToken.textPrimary.color)

                    Divider()
                        .frame(height: 18)

                    ForEach(actions) { item in
                        JadeButton(
                            item.title,
                            systemIcon: item.systemIcon,
                            variant: item.variant,
                            surfaceStyle: .glass,
                            action: item.action
                        )
                    }
                }
                .padding(.horizontal, CGFloat(WeaveSpacing.md.rawValue))
                .padding(.vertical, CGFloat(WeaveSpacing.xs.rawValue))
                .weaveGlassSurface(
                    in: RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.lg.value), style: .continuous),
                    tinted: true,
                    interactive: true
                )
            }
        }
    }
}
