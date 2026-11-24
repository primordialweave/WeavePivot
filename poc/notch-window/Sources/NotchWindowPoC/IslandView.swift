import AppKit
import NotchDomain
import SwiftUI
import UniformTypeIdentifiers

enum L10n {
    static func text(_ key: String) -> String {
        NSLocalizedString(key, bundle: .module, comment: "PoC control")
    }
}

struct IslandView: View {
    @ObservedObject var model: IslandWindowCoordinator
    @FocusState private var focusedControl: Control?
    private enum Control: Hashable { case expand, task, close }

    var body: some View {
        Group {
            if model.machine.presentation == .dormant || model.machine.presentation == .awake {
                Button { model.invoke() } label: {
                    Group {
                        if model.placement?.mode == .notchAdjacent {
                            NotchRestingShape(contentRect: model.placement?.restingContentRect).fill(.black).overlay {
                                if model.machine.presentation == .awake {
                                    NotchRestingShape(contentRect: model.placement?.restingContentRect)
                                        .strokeBorder(Color(nsColor: .controlAccentColor), lineWidth: 2)
                                }
                            }.overlay(alignment: .bottom) {
                                if model.machine.presentation == .awake {
                                    Circle().fill(Color(nsColor: .controlAccentColor))
                                        .frame(width: 4, height: 4).padding(.bottom, 2).accessibilityHidden(true)
                                }
                            }
                        } else {
                            RoundedRectangle(cornerRadius: MotionTokens.radius).fill(.black).overlay {
                                if model.machine.presentation == .awake {
                                    RoundedRectangle(cornerRadius: MotionTokens.radius)
                                        .strokeBorder(Color(nsColor: .controlAccentColor), lineWidth: 2)
                                }
                            }
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea()
                }
                .buttonStyle(.plain)
                .contentShape(NotchRestingShape(contentRect: model.placement?.restingContentRect))
                .accessibilityLabel(L10n.text("island.open"))
            } else {
                Group {
                    if isSingleRow { content }
                    else { ScrollView { content } }
                }
                    .padding(.horizontal, MotionTokens.spacing * 2)
                    .padding(.vertical, isSingleRow ? MotionTokens.spacing : MotionTokens.spacing * 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background {
                        if model.reduceTransparency { Color(nsColor: .windowBackgroundColor) }
                        else { Rectangle().fill(.regularMaterial) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: MotionTokens.radius))
            }
        }
        .onChange(of: model.machine.presentation) { state in
            guard model.machine.hasKeyboardFocus else { return }
            if state == .compact { focusedControl = .expand }
            if state == .expanded { focusedControl = .task }
        }
        .onChange(of: model.machine.hasKeyboardFocus) { focused in
            focusedControl = focused ? (model.machine.presentation == .compact ? .expand : .task) : nil
        }
        .onDrop(of: [UTType.plainText.identifier], isTargeted: Binding(
            get: { model.machine.dragActive },
            set: { model.send($0 ? .dragEntered(valid: true) : .dragExited, animated: false) }
        )) { providers in
            // Type-only experiment. Never load or retain provider/user contents.
            let accepted = providers.contains { $0.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) }
            model.send(.dragEnded, animated: false)
            return accepted
        }
    }

    private var isSingleRow: Bool {
        model.machine.presentation == .compact || model.machine.presentation == .result
    }

    @ViewBuilder private var content: some View {
        if model.machine.childIsPresented {
            VStack(alignment: .leading, spacing: MotionTokens.spacing) {
                Text(L10n.text("task.details"))
                Button(L10n.text("island.close")) { model.send(.escape) }
            }
        } else {
            VStack(alignment: .leading, spacing: MotionTokens.spacing * 2) {
                HStack(spacing: MotionTokens.spacing) {
                    if model.machine.presentation == .result {
                        Label(L10n.text("task.success"), systemImage: "checkmark.circle")
                    } else { Text(L10n.text("island.title")).font(.headline) }
                    if model.machine.activeTaskCount > 0 {
                        Label(String(model.machine.activeTaskCount), systemImage: "hourglass")
                            .monospacedDigit()
                            .accessibilityLabel(L10n.text("task.running"))
                    }
                    Spacer()
                    if model.machine.presentation == .compact {
                        Button { model.send(.expand) } label: {
                            Image(systemName: "arrow.down.right.and.arrow.up.left").frame(minWidth: 28, minHeight: 28)
                        }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L10n.text("island.expand"))
                            .focused($focusedControl, equals: .expand)
                    }
                    Button { model.send(.escape) } label: { Image(systemName: "xmark").frame(minWidth: 28, minHeight: 28) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.text("island.close"))
                        .keyboardShortcut(.escape, modifiers: [])
                        .focused($focusedControl, equals: .close)
                }
                if !isSingleRow {
                    if model.machine.presentation == .error {
                        Label(L10n.text("task.failure"), systemImage: "exclamationmark.triangle")
                    } else {
                        Text(L10n.text("drag.fixture"))
                            .padding(MotionTokens.spacing)
                            .background(Color(nsColor: .controlBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .onDrag { NSItemProvider(object: "WeavePivot PoC fixture" as NSString) }
                    }
                    HStack(spacing: MotionTokens.spacing) {
                        Button(L10n.text("task.start")) { model.simulateTask() }
                            .focused($focusedControl, equals: .task)
                        Button(L10n.text("task.fail")) { model.simulateTask(fail: true) }
                        Button(L10n.text("task.cancel")) { model.cancelTasks() }
                            .disabled(model.machine.activeTaskCount == 0)
                        if model.machine.presentation == .error {
                            Button(L10n.text("task.details")) { model.send(.childPresented(true)) }
                        }
                    }
                }
            }
        }
    }
}
