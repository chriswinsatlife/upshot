import AppKit
import QuartzCore
import SwiftUI
import Testing
@testable import UyuniLiveState
@testable import UyuniLiveStateElements

private final class AttributedTitleAccessibilityNode: NSObject {
    @objc func accessibilityFrame() -> NSRect { NSRect(x: 0, y: 0, width: 10, height: 10) }
    @objc func accessibilityRole() -> NSString { NSAccessibility.Role.button.rawValue as NSString }
    @objc func accessibilityChildren() -> NSArray { [] }
    @objc func accessibilityTitle() -> NSAttributedString { NSAttributedString(string: "Rename") }
}

@MainActor
struct LiveStateElementReportTests {
    init() {
        _ = NSApplication.shared
    }

    func makeWindow(content: NSView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 100, y: 200, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = content
        return window
    }

    func state(_ windows: [NSWindow]) -> LiveStateAppKitElements {
        LiveStateAppKitElements(region: windows.dropFirst().reduce(windows[0].frame) { $0.union($1.frame) })
    }

    @Test func describeParsesWithAndWithoutASlot() {
        #expect(LiveStateCommand.parse("describe") == .command(.describe))
        #expect(LiveStateCommand.parse("slot s1 describe") == .command(.slotInput(slot: "s1", command: .describe)))
        guard case .ignored = LiveStateCommand.parse("describe everything") else {
            Issue.record("A describe line with an argument was not ignored.")
            return
        }
    }

    @Test func framesAreMeasuredFromTheTopLeftOfTheWindow() throws {
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let button = NSButton(title: "Save", target: nil, action: nil)
        button.frame = NSRect(x: 20, y: 250, width: 100, height: 30)
        content.addSubview(button)
        let window = makeWindow(content: content)
        var reader = state([window])
        reader.read(window)
        let found = try #require(reader.elements.first { $0.role == "button" })
        #expect(found.label == "Save")
        #expect(abs(found.frame.minX - 20) < 8)
        #expect(abs(found.frame.minY - 20) < 8)
        #expect(abs(found.frame.width - 100) < 16)
    }

    @Test func swiftUIElementsAreReadWithTheirFramesAndSources() async throws {
        let view = VStack(spacing: 0) {
            Button("Archive") {}
                .frame(width: 400, height: 100)
                .accessibilityCustomContent(Text(verbatim: LiveStateElementSource.contentLabel), Text(verbatim: "Module/Archive.swift:7"))
            Text("Footer").frame(width: 400, height: 200)
        }
        let window = makeWindow(content: NSHostingView(rootView: view))
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        NSApp.finishLaunching()
        LiveStateSwiftUIElements.request()
        for _ in 0..<40 where !LiveStateSwiftUIElements.areReady(in: [window]) { try await Task.sleep(for: .milliseconds(50)) }
        var reader = state([window])
        reader.read(window)
        let button = try #require(reader.elements.first { $0.role == "button" })
        #expect(button.label == "Archive")
        #expect(button.source == LiveStateElementSource(file: "Module/Archive.swift", line: 7))
        #expect(button.frame.minY >= 0 && button.frame.maxY <= 100)
        let footer = try #require(reader.elements.first { $0.label == "Footer" })
        #expect(footer.frame.minY >= 100 && footer.frame.maxY <= 300)
    }

    @Test func anAttributedTitleIsReadAsItsText() throws {
        let object = try #require(LiveStateAccessibilityObject(AttributedTitleAccessibilityNode()))
        #expect(object.title == "Rename")
        #expect(object.role == .button)
        #expect(object.label == nil)
    }

    @Test func hiddenAndScrolledOutElementsAreLeftOutAndCutElementsAreClipped() throws {
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let hidden = NSButton(title: "Hidden", target: nil, action: nil)
        hidden.frame = NSRect(x: 20, y: 250, width: 100, height: 30)
        hidden.isHidden = true
        content.addSubview(hidden)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        let document = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 400))
        for (index, y) in [0.0, 80.0, 300.0].enumerated() {
            let field = NSTextField(labelWithString: "Line \(index)")
            field.frame = NSRect(x: 0, y: y, width: 120, height: 40)
            document.addSubview(field)
        }
        scroll.documentView = document
        content.addSubview(scroll)
        let window = makeWindow(content: content)
        document.scroll(.zero)
        var reader = state([window])
        reader.read(window)
        let labels = reader.elements.compactMap(\.label)
        #expect(labels.contains("Line 0"))
        #expect(labels.contains("Line 1"))
        #expect(!labels.contains("Line 2"))
        #expect(!labels.contains("Hidden"))
        let cut = try #require(reader.elements.first { $0.label == "Line 1" })
        #expect(cut.frame.height <= 21)
        #expect(cut.frame.minY == 200)
    }

    @Test func elementsUnderAFrontWindowAreLeftOut() {
        let back = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let covered = NSTextField(labelWithString: "Covered")
        covered.frame = NSRect(x: 20, y: 20, width: 80, height: 20)
        back.addSubview(covered)
        let front = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        let shown = NSTextField(labelWithString: "Shown")
        shown.frame = NSRect(x: 20, y: 20, width: 80, height: 20)
        front.addSubview(shown)
        let backWindow = makeWindow(content: back)
        let frontWindow = makeWindow(content: front)
        frontWindow.setFrame(NSRect(x: 100, y: 200, width: 200, height: 100), display: false)
        var reader = state([backWindow, frontWindow])
        reader.read(frontWindow)
        reader.read(backWindow)
        #expect(reader.elements.compactMap(\.label) == ["Shown"])
    }

    @Test func secureTextIsNeverWritten() throws {
        let field = NSSecureTextField(string: "open sesame")
        field.frame = NSRect(x: 20, y: 20, width: 200, height: 24)
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        content.addSubview(field)
        let window = makeWindow(content: content)
        var reader = state([window])
        reader.read(window)
        let found = try #require(reader.elements.first { $0.role == "textField" })
        #expect(found.value == nil)
        #expect(found.label == nil)
    }

    @Test func anElementLineCarriesItsParentAndSourceAndEncodesAsJSON() throws {
        let source = try #require(LiveStateElementSource(text: "Module/File.swift:42"))
        let element = LiveStateElement(role: "button", label: "Save", isEnabled: false, frame: CGRect(x: 1.234, y: 2, width: 3, height: 4), parent: 0, source: source)
        let record = LiveStateElementReport.elementsRecord(state: "settings", size: CGSize(width: 10, height: 20), elements: [element], slot: "s1")
        #expect(JSONSerialization.isValidJSONObject(record))
        let written = try #require((record["elements"] as? [[String: Any]])?.first)
        #expect(written["x"] as? Double == 1.23)
        #expect(written["sourceFile"] as? String == "Module/File.swift")
        #expect(written["sourceLine"] as? Int == 42)
        #expect(written["enabled"] as? Bool == false)
        #expect(record["slot"] as? String == "s1")
    }

    @Test func layerAnimationsReportTheirTiming() throws {
        let eased = CABasicAnimation(keyPath: "opacity")
        eased.duration = 0.4
        eased.speed = 2
        eased.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0, 0, 1)
        let report = try #require(LiveStateAnimationReport(animation: eased, key: "fade", uptime: 100, defaultDuration: 0.25))
        #expect(report == LiveStateAnimationReport(property: "opacity", startUptime: 100, duration: 0.2, curve: .cubicBezier(0.2, 0, 0, 1)))
        let delayed = CABasicAnimation(keyPath: "position")
        delayed.beginTime = 101.5
        let later = try #require(LiveStateAnimationReport(animation: delayed, key: nil, uptime: 100, defaultDuration: 0.25))
        #expect(later.startUptime == 101.5)
        #expect(later.duration == 0.25)
        #expect(later.curve == .linear)
        let spring = CASpringAnimation(keyPath: "bounds")
        spring.duration = 1
        guard case .spring = try #require(LiveStateAnimationReport(animation: spring, key: nil, uptime: 0, defaultDuration: 0)).curve else {
            Issue.record("A spring animation did not report a spring curve.")
            return
        }
    }
}
