import CoreGraphics
import Foundation

public struct LiveStateElement: Equatable, Sendable {
    public var role: String
    public var label: String?
    public var value: String?
    public var identifier: String?
    public var isEnabled: Bool
    public var frame: CGRect
    public var parent: Int?
    public var source: LiveStateElementSource?

    public init(role: String, label: String? = nil, value: String? = nil, identifier: String? = nil, isEnabled: Bool = true,
                frame: CGRect, parent: Int? = nil, source: LiveStateElementSource? = nil) {
        self.role = role
        self.label = label
        self.value = value
        self.identifier = identifier
        self.isEnabled = isEnabled
        self.frame = frame
        self.parent = parent
        self.source = source
    }

    public var fields: [String: Any] {
        var fields: [String: Any] = [
            "role": role, "label": label ?? "",
            "x": Self.rounded(frame.minX), "y": Self.rounded(frame.minY), "width": Self.rounded(frame.width), "height": Self.rounded(frame.height),
        ]
        if let value { fields["value"] = value }
        if let identifier { fields["identifier"] = identifier }
        if !isEnabled { fields["enabled"] = false }
        if let parent { fields["parent"] = parent }
        if let source {
            fields["sourceFile"] = source.file
            fields["sourceLine"] = source.line
        }
        return fields
    }

    static let longestText = 400

    static func text(_ value: String?) -> String? {
        guard let value else { return nil }
        let collapsed = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return collapsed.isEmpty ? nil : String(collapsed.prefix(longestText))
    }

    private static func rounded(_ value: CGFloat) -> Double {
        (Double(value) * 100).rounded() / 100
    }
}

struct LiveStateElementList {
    private(set) var elements: [LiveStateElement] = []
    private let origin: CGPoint
    private let yPointsDown: Bool

    init(region: CGRect, yPointsDown: Bool) {
        origin = CGPoint(x: region.minX, y: yPointsDown ? region.minY : region.maxY)
        self.yPointsDown = yPointsDown
    }

    mutating func append(_ element: LiveStateElement, visible: CGRect) -> Int {
        var placed = element
        placed.frame = CGRect(x: visible.minX - origin.x, y: yPointsDown ? visible.minY - origin.y : origin.y - visible.maxY,
                              width: visible.width, height: visible.height)
        elements.append(placed)
        return elements.count - 1
    }

    static func visiblePart(of frame: CGRect, in clip: CGRect, covered: [CGRect]) -> CGRect? {
        let visible = frame.intersection(clip)
        guard !visible.isNull, visible.width >= 1, visible.height >= 1 else { return nil }
        return covered.contains { $0.contains(visible) } ? nil : visible
    }
}

public enum LiveStateElementReport {
    public static let capability = "describe"

    public static func elementsRecord(state: String, size: CGSize, elements: [LiveStateElement], slot: String? = nil) -> [String: Any] {
        var record: [String: Any] = [
            "event": "live_state_elements", "state": state, "windowWidth": Double(size.width), "windowHeight": Double(size.height),
            "elements": elements.map(\.fields),
        ]
        if let slot { record["slot"] = slot }
        return record
    }

    public static func failureRecord(reason: String, slot: String? = nil) -> [String: Any] {
        var record: [String: Any] = ["event": "live_state_describe_failed", "reason": reason]
        if let slot { record["slot"] = slot }
        return record
    }
}
