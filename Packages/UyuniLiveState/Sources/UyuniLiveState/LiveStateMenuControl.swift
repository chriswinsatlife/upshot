import AppKit

@MainActor
public enum LiveStateMenuControl {
    @discardableResult
    public static func openSubmenu(titled title: String) -> Bool {
        LiveStateMenuPresenter.shared.openSubmenu(titled: title)
    }
}
