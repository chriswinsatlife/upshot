#if canImport(AppKit)
import Accessibility
import AppKit
import ApplicationServices

@MainActor
struct LiveStateAccessibilityObject {
    let object: NSObject
    private let accessibility: any NSAccessibilityProtocol

    init?(_ candidate: Any) {
        guard let object = candidate as? NSObject,
              object.responds(to: NSSelectorFromString("accessibilityFrame")),
              object.responds(to: #selector(NSAccessibilityProtocol.accessibilityRole)),
              object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren)) else { return nil }
        self.object = object
        accessibility = unsafeBitCast(object, to: (any NSAccessibilityProtocol).self)
    }

    private func read<Value>(_ selector: Selector, _ value: (any NSAccessibilityProtocol) -> Value?) -> Value? {
        object.responds(to: selector) ? value(accessibility) : nil
    }

    private func text(_ selector: Selector) -> String? {
        guard object.responds(to: selector), let value = object.perform(selector)?.takeUnretainedValue() else { return nil }
        return value as? String ?? (value as? NSAttributedString)?.string
    }

    var frame: CGRect {
        let readFrame: () -> NSRect = accessibility.accessibilityFrame
        return readFrame()
    }
    var children: [LiveStateAccessibilityObject] { (accessibility.accessibilityChildren() ?? []).compactMap(LiveStateAccessibilityObject.init) }
    var role: NSAccessibility.Role? { text(#selector(NSAccessibilityProtocol.accessibilityRole)).map(NSAccessibility.Role.init(rawValue:)) }
    var subrole: NSAccessibility.Subrole? { text(#selector(NSAccessibilityProtocol.accessibilitySubrole)).map(NSAccessibility.Subrole.init(rawValue:)) }
    var roleDescription: String? { text(#selector(NSAccessibilityProtocol.accessibilityRoleDescription)) }
    var isElement: Bool { read(#selector(NSAccessibilityProtocol.isAccessibilityElement)) { $0.isAccessibilityElement() } ?? true }
    var isHidden: Bool { read(#selector(NSAccessibilityProtocol.isAccessibilityHidden)) { $0.isAccessibilityHidden() } ?? false }
    var isEnabled: Bool { read(#selector(NSAccessibilityProtocol.isAccessibilityEnabled)) { $0.isAccessibilityEnabled() } ?? true }
    var label: String? { text(#selector(NSAccessibilityProtocol.accessibilityLabel)) }
    var title: String? { text(#selector(NSAccessibilityProtocol.accessibilityTitle)) }
    var titleElement: LiveStateAccessibilityObject? {
        read(#selector(NSAccessibilityProtocol.accessibilityTitleUIElement)) { $0.accessibilityTitleUIElement() }.flatMap(LiveStateAccessibilityObject.init)
    }
    var value: Any? { read(#selector(NSAccessibilityProtocol.accessibilityValue)) { $0.accessibilityValue() } }
    var placeholder: String? { text(#selector(NSAccessibilityProtocol.accessibilityPlaceholderValue)) }
    var identifier: String? { text(#selector(NSAccessibilityProtocol.accessibilityIdentifier)) }
    var view: NSView? { object as? NSView ?? (object as? NSCell)?.controlView }
}

@MainActor
public enum LiveStateSwiftUIElements {
    public static func request() {
        let application = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        for window in children(of: application, kAXWindowsAttribute) { _ = children(of: window, kAXChildrenAttribute) }
    }

    public static func areReady(in windows: [NSWindow]) -> Bool {
        windows.allSatisfy { window in window.contentView.map(isReady) ?? true }
    }

    private static func isReady(_ view: NSView) -> Bool {
        guard !view.isHidden, !view.bounds.isEmpty else { return true }
        if String(describing: type(of: view)).contains("HostingView"), (view.accessibilityChildren() ?? []).isEmpty { return false }
        return view.subviews.allSatisfy(isReady)
    }

    private static func children(of element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }
}
#endif
