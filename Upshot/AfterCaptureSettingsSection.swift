import SwiftUI

struct AfterCaptureActionsSection: View {
    let type: AfterCaptureType
    let title: String

    var body: some View {
        InterfaceSection(title) {
            ForEach(AfterCaptureAction.actions(for: type)) { action in
                AfterCaptureActionRow(action: action, type: type)
            }
        }
    }
}

private struct AfterCaptureActionRow: View {
    @AppStorage private var isOn: Bool
    private let action: AfterCaptureAction

    init(action: AfterCaptureAction, type: AfterCaptureType) {
        _isOn = AppStorage(wrappedValue: action.defaultValue, action.storageKey(for: type))
        self.action = action
    }

    var body: some View {
        if action == .upload && !CloudCredentialStore.shared.isConfigured {
            InterfaceRow(action.title) {
                if isOn {
                    InterfaceRowStatusText("Paused", help: "Paused until Cloud is set up.")
                }
                InterfaceActionButton("Set Up Cloud…") { SettingsWindowController.show(tab: .cloud) }
                InspectorToggle(action.title, isOn: $isOn)
                    .disabled(!isOn)
            }
        } else {
            InterfaceToggleRow(action.title, isOn: $isOn)
        }
    }
}
