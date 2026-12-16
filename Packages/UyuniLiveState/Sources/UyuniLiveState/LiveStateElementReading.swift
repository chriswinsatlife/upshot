import AppKit
import UyuniLiveStateElements

@MainActor
enum LiveStateElementReading {
    static func elements(of state: PresentedLiveState, menus: LiveStateMenuPresenter, sheet: LiveStateSheet?) -> [LiveStateElement] {
        var reader = LiveStateAppKitElements(region: state.frame)
        if let menuWindow = state.menuWindow, menus.hostWindow === menuWindow { read(menus.panels, in: menuWindow, into: &reader) }
        for window in state.inputWindows {
            if menus.hostWindow === window { read(menus.panels, in: window, into: &reader) }
            if let sheet, sheet.host === window {
                let frame = window.convertToScreen(sheet.frameInWindow)
                let root = reader.add(LiveStateElement(role: "sheet", label: sheet.source.title, frame: .zero), screenFrame: frame)
                reader.read(sheet.container, separatelyFromWindow: true, parent: root)
                reader.cover(frame)
            }
            reader.read(window)
        }
        return reader.elements
    }

    private static func read(_ panels: [LiveStateMenuPanel], in window: NSWindow, into reader: inout LiveStateAppKitElements) {
        for panel in panels.reversed() {
            let frame = window.convertToScreen(panel.frameInWindow)
            let rowsView = panel.rowsView
            let rowsFrame = window.convertToScreen(rowsView.convert(rowsView.bounds, to: nil)).intersection(frame)
            let root = reader.add(LiveStateElement(role: "menu", label: panel.menu.title, frame: .zero), screenFrame: frame)
            func add(_ item: NSMenuItem, role: String, rectangle: NSRect) {
                let value = item.state == .on ? "on" : item.state == .mixed ? "mixed" : nil
                let element = LiveStateElement(role: role, label: item.title, value: value, isEnabled: role == "heading" || item.isEnabled, frame: .zero)
                reader.add(element, screenFrame: window.convertToScreen(rowsView.convert(rectangle, to: nil)), clippedTo: rowsFrame, parent: root)
            }
            for row in rowsView.layout.rows {
                let rectangle = NSRect(x: 0, y: row.top - rowsView.scrollOffset, width: rowsView.bounds.width, height: row.height)
                switch row.kind {
                case .separator: continue
                case .header: add(row.item, role: "heading", rectangle: rectangle)
                case .item: add(row.item, role: "menuItem", rectangle: rectangle)
                case .palette:
                    for (index, item) in row.paletteItems.enumerated() {
                        let x = LiveStateMenuMetrics.paletteInset + CGFloat(index) * LiveStateMenuMetrics.paletteCellWidth
                        add(item, role: "menuItem", rectangle: NSRect(x: x, y: rectangle.minY, width: LiveStateMenuMetrics.paletteCellWidth, height: rectangle.height))
                    }
                case .view:
                    if let view = row.item.view { reader.read(view, separatelyFromWindow: true, parent: root) }
                }
            }
            reader.cover(frame)
        }
    }
}
