#if canImport(AppKit)
import AppKit

@MainActor
public struct LiveStateAppKitElements {
    private static let roles: [NSAccessibility.Role: String] = [
        .staticText: "text", .textField: "textField", .textArea: "textArea", .button: "button", .checkBox: "checkbox", .radioButton: "radioButton",
        .popUpButton: "popUpButton", .menuButton: "menuButton", .image: "image", .slider: "slider", .link: "link", .table: "table", .outline: "outline",
        .list: "list", .row: "row", .cell: "cell", .scrollArea: "scrollArea", .tabGroup: "tabGroup", .window: "window", .sheet: "sheet",
        .group: "group", .toolbar: "toolbar", .splitGroup: "splitGroup",
    ]
    private static let containersKeptOnlyWhenNamed: Set<String> = ["group", "splitGroup", "cell", "column", "unknown", "layoutArea", "layoutItem", "splitter"]
    private static let omittedRoles: Set<String> = ["scrollBar", "valueIndicator"]
    private static let windowButtons: Set<NSAccessibility.Subrole> = [.closeButton, .minimizeButton, .zoomButton, .fullScreenButton]
    private static let deepestLevel = 80

    private var list: LiveStateElementList
    private var covered: [CGRect] = []
    private var separatelyRead: Set<ObjectIdentifier> = []

    public init(region: CGRect) {
        list = LiveStateElementList(region: region, yPointsDown: false)
        clip = region
    }

    private let clip: CGRect

    public var elements: [LiveStateElement] { list.elements }

    public mutating func cover(_ frame: CGRect) {
        covered.append(frame)
    }

    @discardableResult
    public mutating func add(_ element: LiveStateElement, screenFrame: CGRect, clippedTo bounds: CGRect? = nil, parent: Int? = nil) -> Int? {
        guard let visible = LiveStateElementList.visiblePart(of: screenFrame, in: bounds.map(clip.intersection) ?? clip, covered: covered) else { return nil }
        var element = element
        element.parent = parent
        return list.append(element, visible: visible)
    }

    public mutating func read(_ view: NSView, separatelyFromWindow: Bool, parent: Int? = nil) {
        if separatelyFromWindow { separatelyRead.insert(ObjectIdentifier(view)) }
        guard let object = LiveStateAccessibilityObject(view) else { return }
        visitChildren(of: object, clip: visibleFrame(of: view).map(clip.intersection) ?? clip, parent: parent, level: 0)
    }

    public mutating func read(_ window: NSWindow) {
        window.contentView?.layoutSubtreeIfNeeded()
        let windowClip = clip.intersection(window.frame)
        guard !windowClip.isNull, !windowClip.isEmpty else { return }
        let title = LiveStateElement.text(window.title)
        let root = window.styleMask.contains(.titled) ? add(LiveStateElement(role: "window", label: title, frame: .zero), screenFrame: window.frame) : nil
        if let object = LiveStateAccessibilityObject(window) { visitChildren(of: object, clip: windowClip, parent: root, level: 0) }
        if window.isOpaque || window.styleMask.contains(.titled) { cover(window.frame) }
    }

    private mutating func visitChildren(of object: LiveStateAccessibilityObject, clip: CGRect, parent: Int?, level: Int) {
        guard level < Self.deepestLevel else { return }
        for child in object.children { visit(child, clip: clip, parent: parent, level: level + 1) }
    }

    private mutating func visit(_ object: LiveStateAccessibilityObject, clip: CGRect, parent: Int?, level: Int) {
        guard !object.isHidden else { return }
        var clip = clip
        if let view = object.view {
            guard !separatelyRead.contains(ObjectIdentifier(view)), !view.isHiddenOrHasHiddenAncestor, view.alphaValue > 0.01 else { return }
            if let visible = visibleFrame(of: view) { clip = clip.intersection(visible) }
        }
        guard !clip.isNull, !clip.isEmpty else { return }
        let frame = object.frame
        guard !frame.isEmpty else { return visitChildren(of: object, clip: clip, parent: parent, level: level) }
        guard let visible = LiveStateElementList.visiblePart(of: frame, in: clip, covered: covered) else { return }
        let role = Self.role(of: object)
        guard !Self.omittedRoles.contains(role) else { return }
        let element = Self.element(object, role: role)
        let isNamed = element.label != nil || element.identifier != nil || element.source != nil
        let isReported = object.isElement && (isNamed || !Self.containersKeptOnlyWhenNamed.contains(role))
        var index = parent
        if isReported {
            var element = element
            element.parent = parent
            index = list.append(element, visible: visible)
        }
        visitChildren(of: object, clip: role == "scrollArea" ? visible : clip, parent: index, level: level)
    }

    private func visibleFrame(of view: NSView) -> CGRect? {
        guard let window = view.window, view.clipsToBounds || view is NSClipView else { return nil }
        return window.convertToScreen(view.convert(view.visibleRect, to: nil))
    }

    static func role(of object: LiveStateAccessibilityObject) -> String {
        guard let role = object.role else { return "unknown" }
        if role == .checkBox, object.subrole == .switch { return "switch" }
        if let known = roles[role] { return known }
        let name = role.rawValue.hasPrefix("AX") ? String(role.rawValue.dropFirst(2)) : role.rawValue
        return name.prefix(1).lowercased() + name.dropFirst()
    }

    private static func element(_ object: LiveStateAccessibilityObject, role: String) -> LiveStateElement {
        let isSecure = object.subrole == .secureTextField
        let value = isSecure ? nil : LiveStateElement.text(valueText(object.value))
        var label = LiveStateElement.text(object.label) ?? LiveStateElement.text(object.title)
            ?? LiveStateElement.text(valueText(object.titleElement?.value))
        if label == nil, role == "text" { label = value }
        if label == nil { label = LiveStateElement.text(object.placeholder) }
        if label == nil, let subrole = object.subrole, windowButtons.contains(subrole) { label = LiveStateElement.text(object.roleDescription) }
        let identifier = object.identifier.flatMap { $0.isEmpty || $0.hasPrefix("_NS:") ? nil : $0 }
        return LiveStateElement(role: role, label: label, value: value == label ? nil : value, identifier: identifier,
                                isEnabled: isContainer(role) || object.isEnabled, frame: .zero,
                                source: LiveStateElementSource.of(object.object) ?? object.view.flatMap(LiveStateElementSource.of))
    }

    private static func isContainer(_ role: String) -> Bool {
        ["window", "group", "scrollArea", "table", "outline", "list", "row", "cell", "tabGroup", "toolbar", "splitGroup", "text", "image"].contains(role)
    }

    private static func valueText(_ value: Any?) -> String? {
        switch value {
        case let text as String: text
        case let text as NSAttributedString: text.string
        case let number as NSNumber: number.stringValue
        default: nil
        }
    }
}
#endif
