import Accessibility
import Foundation
import ObjectiveC
import SwiftUI

public struct LiveStateElementSource: Equatable, Sendable {
    public let file: String
    public let line: Int

    public init(file: String, line: Int) {
        self.file = file
        self.line = line
    }

    static let contentLabel = "UyuniLiveStateElementSource"
    static let isRequested = CommandLine.arguments.contains("--present-live-state")
    nonisolated(unsafe) private static var associationKey: UInt8 = 0

    var text: String { "\(file):\(line)" }

    init?(text: String) {
        guard let separator = text.lastIndex(of: ":"), let line = Int(text[text.index(after: separator)...]), line > 0 else { return nil }
        self.init(file: String(text[..<separator]), line: line)
    }

    static func of(_ object: Any) -> LiveStateElementSource? {
        if let text = objc_getAssociatedObject(object, &associationKey) as? String { return LiveStateElementSource(text: text) }
        let selector = NSSelectorFromString("accessibilityCustomContent")
        guard let provider = object as? NSObject, provider.responds(to: selector),
              let content = provider.perform(selector)?.takeUnretainedValue() as? [AXCustomContent] else { return nil }
        return content.first { $0.label == contentLabel }.flatMap { LiveStateElementSource(text: $0.value) }
    }

    static func attach(_ source: LiveStateElementSource, to object: AnyObject) {
        objc_setAssociatedObject(object, &associationKey, source.text, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
}

extension View {
    @ViewBuilder
    public func liveStateElementSource(file: String = #fileID, line: Int = #line) -> some View {
        if LiveStateElementSource.isRequested {
            accessibilityCustomContent(Text(verbatim: LiveStateElementSource.contentLabel),
                                       Text(verbatim: LiveStateElementSource(file: file, line: line).text))
        } else {
            self
        }
    }
}

#if canImport(AppKit)
import AppKit

extension NSView {
    @discardableResult
    public func liveStateElementSource(file: String = #fileID, line: Int = #line) -> Self {
        if LiveStateElementSource.isRequested { LiveStateElementSource.attach(LiveStateElementSource(file: file, line: line), to: self) }
        return self
    }
}
#elseif canImport(UIKit)
import UIKit

extension UIView {
    @discardableResult
    public func liveStateElementSource(file: String = #fileID, line: Int = #line) -> Self {
        if LiveStateElementSource.isRequested { LiveStateElementSource.attach(LiveStateElementSource(file: file, line: line), to: self) }
        return self
    }
}
#endif
