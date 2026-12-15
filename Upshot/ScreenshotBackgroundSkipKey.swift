import AppKit

enum ScreenshotBackgroundSkipKey: String, CaseIterable, Identifiable {
    case off
    case option
    case command

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: "Off"
        case .option: "⌥ Option"
        case .command: "⌘ Command"
        }
    }

    private var modifier: HotkeyShortcut.Modifiers {
        switch self {
        case .off: []
        case .option: .option
        case .command: .command
        }
    }

    static func isHeld(ignoringShortcutFor action: CaptureHotkeyAction? = nil) -> Bool {
        let modifier = UpshotPreferences.screenshotBackgroundSkipKey.modifier
        guard !modifier.isEmpty, HotkeyShortcut.Modifiers(from: NSEvent.modifierFlags).contains(modifier) else { return false }
        guard let action, let shortcut = CaptureHotkeyPreferences.shortcut(for: action) else { return true }
        return !shortcut.modifiers.contains(modifier)
    }
}
