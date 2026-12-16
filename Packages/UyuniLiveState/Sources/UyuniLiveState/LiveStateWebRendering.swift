import AppKit
import WebKit

@MainActor
enum LiveStateWebRendering {
    private static let configured = NSHashTable<WKWebView>.weakObjects()
    private static let selector = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")

    static func maintain(in windows: [NSWindow]) {
        for window in windows {
            if let content = window.contentView, visit(content) {
                NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
            }
        }
    }

    private static func visit(_ view: NSView) -> Bool {
        var changed = false
        if let webView = view as? WKWebView, !configured.contains(webView), webView.responds(to: selector) {
            typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
            let setter = unsafeBitCast(webView.method(for: selector), to: Setter.self)
            setter(webView, selector, false)
            configured.add(webView)
            changed = true
            LiveStateLog.event("web_view_occlusion_detection_disabled", ["windowNumber": webView.window?.windowNumber ?? 0])
        }
        for child in view.subviews {
            if visit(child) { changed = true }
        }
        return changed
    }
}
