import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

@MainActor
enum AutomationTargetResolver {
    static func availableContent() async throws -> SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }

    static func resolveDisplay(_ selector: String?, from displays: [SCDisplay]) throws -> SCDisplay {
        guard !displays.isEmpty else {
            throw AutomationError.message("No display is available.")
        }
        guard let raw = selector?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            let activeID = ActiveDisplayResolver.activeDisplayID(preferPointer: false)
            return displays.first(where: { $0.displayID == activeID }) ?? displays[0]
        }
        let lower = raw.lowercased()
        if lower == "main" || lower == "primary" {
            let mainID = CGMainDisplayID()
            return displays.first(where: { $0.displayID == mainID }) ?? displays[0]
        }
        if let numeric = UInt32(raw) {
            if let exact = displays.first(where: { $0.displayID == numeric }) {
                return exact
            }
            let index = Int(numeric)
            let ordered = orderedDisplays(displays)
            if index >= 1, index <= ordered.count {
                return ordered[index - 1]
            }
        }
        throw AutomationError.message("Unknown display \"\(raw)\". Pass a 1-based index (1-\(displays.count)), \"main\", or a display ID.")
    }

    static func orderedDisplays(_ displays: [SCDisplay]) -> [SCDisplay] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return displays }
        var activeIDs = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &activeIDs, &count) == .success else { return displays }
        let byID = Dictionary(uniqueKeysWithValues: displays.map { ($0.displayID, $0) })
        let ordered = activeIDs.compactMap { byID[$0] }
        let remaining = displays.filter { d in !ordered.contains(where: { $0.displayID == d.displayID }) }
        return ordered + remaining
    }

    static func resolveWindow(windowSelector: String?, appSelector: String?, from windows: [SCWindow]) throws -> SCWindow {
        let trimmedWindow = windowSelector?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedApp = appSelector?.trimmingCharacters(in: .whitespacesAndNewlines)
        let ownBundleID = Bundle.main.bundleIdentifier

        let candidates = windows.filter { window in
            guard window.isOnScreen, window.windowLayer == 0,
                  window.frame.width >= 32, window.frame.height >= 32 else {
                return false
            }
            if let ownBundleID, window.owningApplication?.bundleIdentifier == ownBundleID {
                let explicitlyTargetsUpshot =
                    (trimmedApp?.localizedCaseInsensitiveContains("upshot") == true) ||
                    (trimmedWindow?.localizedCaseInsensitiveContains("upshot") == true) ||
                    (trimmedWindow.flatMap(UInt32.init) == window.windowID)
                return explicitlyTargetsUpshot
            }
            return true
        }

        if let trimmedWindow, !trimmedWindow.isEmpty, let windowID = UInt32(trimmedWindow) {
            if let match = candidates.first(where: { $0.windowID == windowID })
                ?? windows.first(where: { $0.windowID == windowID }) {
                return match
            }
            throw AutomationError.message("No window found with ID \(windowID).")
        }

        var filtered = candidates
        if let trimmedApp, !trimmedApp.isEmpty {
            filtered = filtered.filter { window in
                let appName = window.owningApplication?.applicationName ?? ""
                let bundleID = window.owningApplication?.bundleIdentifier ?? ""
                return appName.localizedCaseInsensitiveContains(trimmedApp)
                    || bundleID.localizedCaseInsensitiveContains(trimmedApp)
            }
        }
        if let trimmedWindow, !trimmedWindow.isEmpty {
            filtered = filtered.filter { window in
                let title = window.title ?? ""
                let appName = window.owningApplication?.applicationName ?? ""
                return title.localizedCaseInsensitiveContains(trimmedWindow)
                    || appName.localizedCaseInsensitiveContains(trimmedWindow)
            }
        }

        if let match = filtered.first {
            return match
        }
        let targetDesc = [trimmedApp.map { "app \"\($0)\"" }, trimmedWindow.map { "window \"\($0)\"" }]
            .compactMap { $0 }
            .joined(separator: " and ")
        throw AutomationError.message("No visible window matched \(targetDesc.isEmpty ? "the target" : targetDesc).")
    }

    static func parseQuartzRect(_ raw: String) throws -> CGRect {
        let parts = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 4,
              let x = Double(parts[0]), let y = Double(parts[1]),
              let width = Double(parts[2]), let height = Double(parts[3]),
              x.isFinite, y.isFinite, width.isFinite, height.isFinite,
              width > 0, height > 0 else {
            throw AutomationError.message("Invalid rect \"\(raw)\". Use x,y,width,height with positive width and height.")
        }
        return CGRect(x: x, y: y, width: width, height: height)
    }

    static func appKitRect(quartzRect: CGRect, display: SCDisplay?) -> CGRect {
        let globalQuartz: CGRect
        if let display {
            globalQuartz = CGRect(
                x: display.frame.minX + quartzRect.minX,
                y: display.frame.minY + quartzRect.minY,
                width: quartzRect.width,
                height: quartzRect.height
            )
        } else {
            globalQuartz = quartzRect
        }
        return ActiveDisplayResolver.appKitRect(fromQuartz: globalQuartz)
    }

    static func captureSource(for window: SCWindow) -> CaptureSource? {
        guard let app = window.owningApplication else { return nil }
        let title = window.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = CaptureSource(
            bundleIdentifier: app.bundleIdentifier.isEmpty ? nil : app.bundleIdentifier,
            appName: app.applicationName,
            windowTitle: title?.isEmpty == false ? title : nil
        )
        return CaptureContextProbe.enrich(base, pid: app.processID)
    }

    static func recordingSource(
        displaySelector: String?,
        windowSelector: String?,
        appSelector: String?,
        rectString: String?
    ) async throws -> ScreenRecordingSource {
        let content = try await ScreenRecordingCapture.availableContent()
        if (windowSelector?.isEmpty == false) || (appSelector?.isEmpty == false) {
            let window = try resolveWindow(windowSelector: windowSelector, appSelector: appSelector, from: content.windows)
            return ScreenRecordingSource(kind: .window(window))
        }
        if let rectString, !rectString.isEmpty {
            let quartzRect = try parseQuartzRect(rectString)
            let explicitDisplay = try displaySelector.map { try resolveDisplay($0, from: content.displays) }
            let appKit = appKitRect(quartzRect: quartzRect, display: explicitDisplay)
            let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: appKit.midX, y: appKit.midY)) })
                ?? NSScreen.screens.first(where: { $0.frame.intersects(appKit) })
            let display: SCDisplay
            if let explicitDisplay {
                display = explicitDisplay
            } else if let screen, let id = ActiveDisplayResolver.displayID(for: screen),
                      let matched = content.displays.first(where: { $0.displayID == id }) {
                display = matched
            } else {
                display = try resolveDisplay(nil, from: content.displays)
            }
            let screenFrame = NSScreen.screens.first(where: { ActiveDisplayResolver.displayID(for: $0) == display.displayID })?.frame ?? appKit
            let snapped = RecordingAreaGeometry.snapped(
                appKit.intersection(screenFrame),
                scale: screen?.backingScaleFactor ?? 2,
                ratio: nil,
                in: screenFrame
            )
            guard snapped.width >= 2, snapped.height >= 2 else {
                throw AutomationError.message("The requested rect does not overlap the target display.")
            }
            return ScreenRecordingSource(kind: .area(display: display, rect: snapped))
        }
        let display = try resolveDisplay(displaySelector, from: content.displays)
        return ScreenRecordingSource(kind: .fullscreen(display))
    }
}
