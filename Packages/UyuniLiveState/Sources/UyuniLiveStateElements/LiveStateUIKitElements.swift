#if canImport(UIKit)
import UIKit

@MainActor
public struct LiveStateUIKitElements {
    private static let deepestLevel = 80
    private static let readInterval = Duration.milliseconds(100)
    private static let fewestReads = 5
    private static let mostReads = 30
    private var list: LiveStateElementList
    private let screen: CGRect

    public static func read() async -> (size: CGSize, elements: [LiveStateElement])? {
        await LiveStateSimulatorAutomation.whileOn {
            var previous = readOnce()
            for count in 1...mostReads {
                try? await Task.sleep(for: readInterval)
                let current = readOnce()
                if count >= fewestReads, let current, current.elements == previous?.elements, current.size == previous?.size, areHostingViewsReady() { return current }
                previous = current
            }
            return previous
        }
    }

    private static func areHostingViewsReady() -> Bool {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).allSatisfy(isReady)
    }

    private static func isReady(_ view: UIView) -> Bool {
        guard !view.isHidden, !view.bounds.isEmpty else { return true }
        if String(describing: type(of: view)).contains("HostingView"), children(of: view).isEmpty { return false }
        return view.subviews.allSatisfy(isReady)
    }

    private static func readOnce() -> (size: CGSize, elements: [LiveStateElement])? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return nil }
        let windows = scene.windows.enumerated()
            .filter { !$0.element.isHidden && $0.element.alpha > 0.01 }
            .sorted { ($0.element.windowLevel.rawValue, $0.offset) > ($1.element.windowLevel.rawValue, $1.offset) }
            .map(\.element)
        var reader = LiveStateUIKitElements(screen: scene.screen.bounds)
        for window in windows {
            window.layoutIfNeeded()
            reader.visit(window, clip: reader.screen, parent: nil, level: 0)
        }
        return (reader.screen.size, reader.list.elements)
    }

    private init(screen: CGRect) {
        self.screen = screen
        list = LiveStateElementList(region: screen, yPointsDown: true)
    }

    private mutating func visit(_ object: NSObject, clip: CGRect, parent: Int?, level: Int) {
        guard level < Self.deepestLevel, !object.accessibilityElementsHidden else { return }
        var clip = clip
        let view = object as? UIView
        if let view {
            guard !view.isHidden, view.alpha > 0.01 else { return }
            if view.clipsToBounds { clip = clip.intersection(view.convert(view.bounds, to: nil)) }
        }
        guard !clip.isNull, !clip.isEmpty else { return }
        if object.isAccessibilityElement {
            let accessibilityFrame: CGRect = object.accessibilityFrame
            guard let visible = LiveStateElementList.visiblePart(of: accessibilityFrame, in: clip, covered: []) else { return }
            _ = append(object, role: Self.role(of: object), visible: visible, parent: parent)
            return
        }
        var index = parent
        let objectFrame: CGRect = object.accessibilityFrame
        let frame = view.map { $0.convert($0.bounds, to: nil) } ?? objectFrame
        let role = object is UITableView || object is UICollectionView ? "list" : object is UIScrollView ? "scrollArea" : "group"
        if role != "group" || LiveStateElement.text(object.accessibilityLabel) != nil || LiveStateElementSource.of(object) != nil,
           let visible = LiveStateElementList.visiblePart(of: frame, in: clip, covered: []) {
            index = append(object, role: role, visible: visible, parent: parent)
        }
        for child in Self.children(of: object) { visit(child, clip: clip, parent: index, level: level + 1) }
    }

    private mutating func append(_ object: NSObject, role: String, visible: CGRect, parent: Int?) -> Int {
        let isSecure = (object as? UITextField)?.isSecureTextEntry == true
        let value = isSecure ? nil : LiveStateElement.text(object.accessibilityValue)
        let label = LiveStateElement.text(object.accessibilityLabel) ?? LiveStateElement.text((object as? UITextField)?.placeholder)
        let identifier = (object as? any UIAccessibilityIdentification)?.accessibilityIdentifier
        return list.append(LiveStateElement(role: role, label: label, value: value == label ? nil : value, identifier: identifier.flatMap { $0.isEmpty ? nil : $0 },
                                            isEnabled: !object.accessibilityTraits.contains(.notEnabled), frame: .zero, parent: parent,
                                            source: LiveStateElementSource.of(object)), visible: visible)
    }

    private static func children(of object: NSObject) -> [NSObject] {
        if let elements = object.accessibilityElements, !elements.isEmpty { return elements.compactMap { $0 as? NSObject } }
        let count = object.accessibilityElementCount()
        if count > 0, count != NSNotFound { return (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject } }
        return (object as? UIView)?.subviews ?? []
    }

    private static func role(of object: NSObject) -> String {
        let traits = object.accessibilityTraits
        if object is UITextField { return "textField" }
        if object is UITextView { return "textArea" }
        if object is UISlider || traits.contains(.adjustable) { return "slider" }
        if object is UISwitch || traits.contains(.toggleButton) { return "switch" }
        if traits.contains(.searchField) { return "searchField" }
        if traits.contains(.link) { return "link" }
        if traits.contains(.keyboardKey) { return "key" }
        if traits.contains(.button) { return "button" }
        if traits.contains(.header) { return "heading" }
        if traits.contains(.image) { return "image" }
        if traits.contains(.staticText) { return "text" }
        return "element"
    }
}
#endif
