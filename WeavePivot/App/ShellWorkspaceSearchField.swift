import SwiftUI
import WeaveDesignSystem

struct ShellWorkspaceSearchField: View {
    let prompt: String
    let clearLabel: String
    @Binding var text: String
    let focusRequest: Int
    var resignFocusRequest: Int = 0
    var accessibilityID = "workspace-search"

    @State private var focused = false
    @State private var tapFocusRequest = 0

    var body: some View {
        JadeSearchCapsule(
            hasQuery: !text.isEmpty,
            focused: focused,
            clearLabel: clearLabel,
            shortcut: "⌘K",
            clear: { text = "" }
        ) {
            JadeWorkspaceSearchInput(
                prompt: prompt,
                text: $text,
                focused: $focused,
                focusRequest: focusRequest + tapFocusRequest,
                resignFocusRequest: resignFocusRequest,
                accessibilityID: accessibilityID
            )
        }
        .contentShape(Capsule())
        .onTapGesture {
            if !focused {
                tapFocusRequest += 1
            }
        }
    }
}
