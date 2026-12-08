import AppKit
import SwiftUI

struct AnnotationImageOperationsMenu: View {
    let model: AnnotationEditorModel

    @State private var anchorView: NSView?

    private var isDisabled: Bool {
        model.isCropping || model.isCommitting || model.isProcessingImage
    }

    var body: some View {
        Button(action: presentMenu) {
            HStack(spacing: Space.xs) {
                Image(systemName: "rotate.right")
                Image(systemName: "chevron.down")
                    .font(.system(size: IconSize.disclosureChevron, weight: .bold))
                    .foregroundStyle(Palette.secondaryLabel)
            }
            .padding(.horizontal, Space.xs)
            .background(ToolbarMenuAnchor(view: $anchorView))
        }
        .accessibilityLabel("Image")
        .disabled(isDisabled)
        .help("Rotate, flip, or combine images")
    }

    private func presentMenu() {
        guard !isDisabled, let anchorView else { return }
        let menu = NSMenu()
        let handler = MenuActionHandler()
        for operation in AnnotationImageTransform.allCases {
            let item = NSMenuItem(
                title: operation.title,
                action: #selector(MenuActionHandler.performAction(_:)),
                keyEquivalent: ""
            )
            item.target = handler
            item.representedObject = MenuActionBox { [model] in
                Task { await model.transformImage(operation) }
            }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        for layout in AnnotationImageCombination.allCases {
            let item = NSMenuItem(
                title: layout.title,
                action: #selector(MenuActionHandler.performAction(_:)),
                keyEquivalent: ""
            )
            item.target = handler
            item.representedObject = MenuActionBox { [model] in
                model.chooseImageToCombine(layout)
            }
            menu.addItem(item)
        }
        let origin = NSPoint(x: 0, y: anchorView.bounds.height + 6)
        withExtendedLifetime(handler) {
            _ = menu.popUp(positioning: nil, at: origin, in: anchorView)
        }
    }
}

private final class MenuActionBox: NSObject {
    let run: @MainActor () -> Void

    init(_ run: @escaping @MainActor () -> Void) {
        self.run = run
    }
}

private final class MenuActionHandler: NSObject {
    @objc func performAction(_ sender: NSMenuItem) {
        guard let box = sender.representedObject as? MenuActionBox else { return }
        box.run()
    }
}

private struct ToolbarMenuAnchor: NSViewRepresentable {
    @Binding var view: NSView?

    func makeNSView(context: Context) -> NSView {
        let nsView = NSView()
        DispatchQueue.main.async { self.view = nsView }
        return nsView
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if view !== nsView {
            DispatchQueue.main.async { self.view = nsView }
        }
    }
}
