import AppKit
import QuartzCore
import SwiftUI
import UyuniLiveStateElements

struct ElementReportView: View {
    static let contentSize = CGSize(width: 480, height: 420)
    static let sourceLine = #line
    static let sourceFile = "packages/uyuni_live_state_swift/Sources/UyuniLiveStateFixtureApplication/FixtureElementViews.swift"
    @State private var reminders = true
    @State private var name = "Morning review"

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Element Report").font(.title.bold()).liveStateElementSource()
            TextField("Name", text: $name).accessibilityIdentifier("element_report_name").liveStateElementSource()
            Toggle("Reminders", isOn: $reminders).liveStateElementSource()
            MovingPanel().frame(height: 60)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(1...30, id: \.self) { Text("Entry \($0)") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .border(.separator)
        }
        .padding(24)
        .frame(width: Self.contentSize.width, height: Self.contentSize.height)
    }
}

private struct MovingPanel: NSViewRepresentable {
    func makeNSView(context: Context) -> MovingPanelView { MovingPanelView() }
    func updateNSView(_ view: MovingPanelView, context: Context) {}
}

final class MovingPanelView: NSView {
    static let duration = 0.4
    private let marker = NSView(frame: NSRect(x: 0, y: 12, width: 36, height: 36))

    init() {
        super.init(frame: .zero)
        marker.wantsLayer = true
        marker.layer?.backgroundColor = NSColor.labelColor.cgColor
        marker.layer?.cornerRadius = 8
        addSubview(marker)
        let button = NSButton(title: "Move", target: self, action: #selector(move))
        button.frame = NSRect(x: 340, y: 14, width: 80, height: 32)
        button.liveStateElementSource()
        addSubview(button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func move() {
        guard let layer = marker.layer else { return }
        let animation = CABasicAnimation(keyPath: "transform.translation.x")
        animation.fromValue = 0
        animation.toValue = 240
        animation.duration = Self.duration
        animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0, 0, 1)
        layer.add(animation, forKey: "move")
    }
}
