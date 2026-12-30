import SwiftUI

enum SettingsConnectionStatus: Equatable {
    case unchecked
    case checking
    case connected
    case failed(String)

    var failureMessage: String? {
        guard case .failed(let message) = self else { return nil }
        return message
    }
}

struct SettingsConnectionStatusLabel: View {
    let status: SettingsConnectionStatus
    let isConfigured: Bool

    var body: some View {
        if !isConfigured {
            Text("Not configured")
                .font(.dsBody)
                .foregroundStyle(Palette.secondaryLabel)
        } else {
            switch status {
            case .unchecked:
                Text("Not verified")
                    .font(.dsBody)
                    .foregroundStyle(Palette.secondaryLabel)
            case .checking:
                HStack(spacing: Space.s) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Checking…")
                        .font(.dsBody)
                        .foregroundStyle(Palette.secondaryLabel)
                }
            case .connected:
                HStack(spacing: Space.xs) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: IconSize.row))
                        .foregroundStyle(Palette.success)
                    Text("Connected")
                        .font(.dsBody)
                        .foregroundStyle(Palette.label)
                }
            case .failed:
                HStack(spacing: Space.xs) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: IconSize.row))
                    Text("Failed")
                        .font(.dsBody)
                }
                .foregroundStyle(Palette.destructiveLabel)
            }
        }
    }
}
