import AppKit
import Darwin
import Foundation
import InjectionLite

@_cdecl("macos_hot_reload_start")
public func macOSHotReloadStart() {
    setvbuf(stdout, nil, _IOLBF, 0)
    setvbuf(stderr, nil, _IONBF, 0)
    DispatchQueue.main.async { HotReloadEventLog.shared.start() }
}

@MainActor
final class HotReloadEventLog {
    static let shared = HotReloadEventLog()
    private var eventLogHandle: FileHandle?
    private var compilingFile: String?
    private var compilationStart = Date()

    func start() {
        if let eventLogPath = ProcessInfo.processInfo.environment["MACOS_HOT_RELOAD_EVENT_LOG"] {
            if !FileManager.default.fileExists(atPath: eventLogPath) {
                _ = FileManager.default.createFile(atPath: eventLogPath, contents: nil)
            }
            eventLogHandle = FileHandle(forWritingAtPath: eventLogPath)
            eventLogHandle?.seekToEndOfFile()
        }
        record(["event": "started", "process": Int(getpid())], at: Date())
        Recompiler.onCompilationEvent = { file, status, detail in
            let occurred = Date()
            DispatchQueue.main.async {
                if status == "compiling" {
                    self.compilingFile = file
                    self.compilationStart = occurred
                }
                var fields: [String: Any] = ["event": status, "file": file]
                if let detail { fields["detail"] = detail }
                self.record(fields, at: occurred)
            }
        }
        NotificationCenter.default.addObserver(forName: Notification.Name("INJECTION_BUNDLE_NOTIFICATION"), object: nil, queue: nil) { _ in
            let occurred = Date()
            DispatchQueue.main.async { self.reloaded(at: occurred) }
        }
    }

    private func record(_ fields: [String: Any], at occurred: Date) {
        var entry = fields
        entry["time"] = occurred.timeIntervalSince1970
        guard let handle = eventLogHandle,
              let data = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]) else { return }
        handle.write(data + Data("\n".utf8))
    }

    private func reloaded(at occurred: Date) {
        guard let file = compilingFile else { return }
        record([
            "event": "reloaded", "file": file,
            "milliseconds": Int(occurred.timeIntervalSince(compilationStart) * 1000)
        ], at: occurred)
        for window in NSApplication.shared.windows {
            if let view = window.contentView { invalidate(view) }
        }
    }

    private func invalidate(_ view: NSView) {
        view.needsLayout = true
        view.needsDisplay = true
        for child in view.subviews { invalidate(child) }
    }
}
