import AppKit
import ApplicationServices
import Foundation

nonisolated enum CaptureContextProbe {
    private static let axTimeoutSeconds: Float = 0.08
    private static let maxVisitedNodes = 48
    private static let maxDepth = 6

    private static let browserHints: [String] = [
        "safari", "chrome", "chromium", "arc", "dia", "brave", "edge",
        "firefox", "orion", "vivaldi", "opera", "zen", "helium", "comet",
        "duckduckgo", "kagi", "sigmaos", "browser"
    ]

    static func enrich(_ source: CaptureSource, pid: pid_t?) -> CaptureSource {
        var enriched = source
        let accessibilityTrusted = AXIsProcessTrusted()
        var accessibilityWindowFound = false
        if let pid, pid > 0, pid != getpid(), accessibilityTrusted {
            let ax = readAXContext(pid: pid, source: source)
            accessibilityWindowFound = ax.windowFound
            if let url = ax.url {
                enriched.url = url
                enriched.domain = normalizedDomain(from: url)
            }
            if let docPath = ax.documentPath {
                enriched.documentPath = docPath
            }
        }
        if enriched.documentPath == nil, let title = enriched.windowTitle {
            enriched.documentPath = extractExistingPath(from: title)
        }
        if let path = enriched.documentPath, let git = resolveGitInfo(forPath: path) {
            enriched.repoName = git.repoName
            enriched.repoRoot = git.repoRoot
            enriched.gitBranch = git.branch
        }
        AppLog.event("capture", "capture_context_probed", fields: [
            "bundle_id": source.bundleIdentifier ?? "",
            "accessibility_trusted": String(accessibilityTrusted),
            "accessibility_window_found": String(accessibilityWindowFound),
            "is_browser": String(isBrowser(source)),
            "has_url": String(enriched.url != nil),
            "has_document_path": String(enriched.documentPath != nil),
            "has_repo": String(enriched.repoName != nil),
        ])
        return enriched
    }

    static func normalizedDomain(from rawURL: String) -> String? {
        guard let components = URLComponents(string: rawURL),
              let host = components.host?.lowercased(), !host.isEmpty else {
            return nil
        }
        if let port = components.port, port != 80, port != 443 {
            return "\(host):\(port)"
        }
        return host
    }

    static func resolveGitInfo(forPath rawPath: String) -> (repoName: String, repoRoot: String, branch: String?)? {
        let fileManager = FileManager.default
        let expanded = (rawPath as NSString).expandingTildeInPath
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: expanded, isDirectory: &isDir) else { return nil }
        var current = URL(fileURLWithPath: expanded, isDirectory: isDir.boolValue)
        if !isDir.boolValue {
            current.deleteLastPathComponent()
        }

        for _ in 0..<24 {
            let dotGit = current.appendingPathComponent(".git")
            var dotGitIsDir: ObjCBool = false
            if fileManager.fileExists(atPath: dotGit.path, isDirectory: &dotGitIsDir) {
                let gitDirURL: URL?
                if dotGitIsDir.boolValue {
                    gitDirURL = dotGit
                } else {
                    gitDirURL = resolveGitDirPointer(file: dotGit, relativeTo: current)
                }
                let branch = gitDirURL.flatMap(readBranch(fromGitDir:))
                let repoRoot = current.standardizedFileURL.path
                let repoName = current.lastPathComponent
                return (repoName, repoRoot, branch)
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            current = parent
        }
        return nil
    }

    private static func resolveGitDirPointer(file: URL, relativeTo base: URL) -> URL? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("gitdir:") {
                let raw = trimmed.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
                guard !raw.isEmpty else { return nil }
                if raw.hasPrefix("/") {
                    return URL(fileURLWithPath: raw, isDirectory: true)
                }
                return URL(fileURLWithPath: raw, relativeTo: base).standardizedFileURL
            }
        }
        return nil
    }

    private static func readBranch(fromGitDir gitDir: URL) -> String? {
        let headURL = gitDir.appendingPathComponent("HEAD")
        guard let content = try? String(contentsOf: headURL, encoding: .utf8) else { return nil }
        let line = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.hasPrefix("ref: refs/heads/") {
            return String(line.dropFirst("ref: refs/heads/".count))
        }
        if line.hasPrefix("ref: ") {
            return String(line.dropFirst("ref: ".count))
        }
        if line.count >= 7 {
            return String(line.prefix(7))
        }
        return nil
    }

    private static func extractExistingPath(from title: String) -> String? {
        let fileManager = FileManager.default
        let pattern = #"(?:~|\/)[^\s"'<>|;:()\[\]{}]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(title.startIndex..<title.endIndex, in: title)
        for match in regex.matches(in: title, range: range) {
            guard let swiftRange = Range(match.range, in: title) else { continue }
            var candidate = String(title[swiftRange])
            while candidate.hasSuffix(".") || candidate.hasSuffix(",") || candidate.hasSuffix(":") {
                candidate.removeLast()
            }
            let expanded = (candidate as NSString).expandingTildeInPath
            if fileManager.fileExists(atPath: expanded) {
                return URL(fileURLWithPath: expanded).standardizedFileURL.path
            }
        }
        return nil
    }

    private static func isBrowser(_ source: CaptureSource) -> Bool {
        let id = source.bundleIdentifier?.lowercased() ?? ""
        let name = source.appName.lowercased()
        return browserHints.contains { id.contains($0) || name.contains($0) }
    }

    private static func readAXContext(pid: pid_t, source: CaptureSource) -> (windowFound: Bool, url: String?, documentPath: String?) {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, axTimeoutSeconds)

        guard let window = targetWindow(of: appElement, expectedTitle: source.windowTitle) else {
            return (false, nil, nil)
        }
        AXUIElementSetMessagingTimeout(window, axTimeoutSeconds)

        var foundURL: String?
        var foundPath: String?

        if let document = stringAttribute(window, kAXDocumentAttribute) {
            if let web = normalizedWebURL(document) {
                foundURL = web
            } else if let path = localPath(from: document) {
                foundPath = path
            }
        }

        if foundURL == nil, isBrowser(source) {
            foundURL = findBrowserURL(in: window)
        }

        return (true, foundURL, foundPath)
    }

    private static func targetWindow(of appElement: AXUIElement, expectedTitle: String?) -> AXUIElement? {
        let focused = elementAttribute(appElement, kAXFocusedWindowAttribute)
        if let expected = expectedTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !expected.isEmpty {
            if let focused, titlesMatch(stringAttribute(focused, kAXTitleAttribute), expected) {
                return focused
            }
            if let windows = arrayAttribute(appElement, kAXWindowsAttribute) {
                if let exact = windows.first(where: { stringAttribute($0, kAXTitleAttribute) == expected }) {
                    return exact
                }
                if let fuzzy = windows.first(where: { titlesMatch(stringAttribute($0, kAXTitleAttribute), expected) }) {
                    return fuzzy
                }
            }
        }
        if let focused { return focused }
        if let main = elementAttribute(appElement, kAXMainWindowAttribute) {
            return main
        }
        return arrayAttribute(appElement, kAXWindowsAttribute)?.first
    }

    private static func titlesMatch(_ axTitle: String?, _ expected: String) -> Bool {
        guard let raw = axTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return false
        }
        if raw == expected { return true }
        let a = raw.lowercased()
        let b = expected.lowercased()
        if a.contains(b) || b.contains(a) { return true }
        let prefixA = String(a.prefix(18))
        let prefixB = String(b.prefix(18))
        return prefixA.count >= 8 && (a.hasPrefix(prefixB) || b.hasPrefix(prefixA))
    }

    private static func findBrowserURL(in window: AXUIElement) -> String? {
        var queue: [(element: AXUIElement, depth: Int)] = [(window, 0)]
        var index = 0
        var visited = 0
        var addressBarCandidate: String?

        while index < queue.count, visited < maxVisitedNodes {
            let (current, depth) = queue[index]
            index += 1
            visited += 1
            AXUIElementSetMessagingTimeout(current, axTimeoutSeconds)

            let role = stringAttribute(current, kAXRoleAttribute) ?? ""
            if role == "AXWebArea" {
                if let url = urlAttribute(current, "AXURL"), let web = normalizedWebURL(url) {
                    return web
                }
            }

            if addressBarCandidate == nil, (role == kAXTextFieldRole as String || role == kAXComboBoxRole as String) {
                let subrole = stringAttribute(current, kAXSubroleAttribute) ?? ""
                let desc = (stringAttribute(current, kAXDescriptionAttribute) ?? "").lowercased()
                let title = (stringAttribute(current, kAXTitleAttribute) ?? "").lowercased()
                let identifier = (stringAttribute(current, kAXIdentifierAttribute) ?? "").lowercased()
                let looksLikeAddressBar = subrole == "AXSearchField"
                    || desc.contains("address") || desc.contains("url") || desc.contains("location") || desc.contains("search")
                    || title.contains("address") || title.contains("url")
                    || identifier.contains("url") || identifier.contains("address") || identifier.contains("omnibox")
                if looksLikeAddressBar, let raw = stringAttribute(current, kAXValueAttribute),
                   let web = normalizedWebURL(raw, allowImplicitScheme: true) {
                    addressBarCandidate = web
                }
            }

            guard depth < maxDepth else { continue }
            guard let children = arrayAttribute(current, kAXChildrenAttribute) else { continue }
            for child in children.prefix(16) {
                queue.append((child, depth + 1))
            }
        }
        return addressBarCandidate
    }

    private static func normalizedWebURL(_ raw: String, allowImplicitScheme: Bool = false) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            guard let comps = URLComponents(string: trimmed), let host = comps.host, !host.isEmpty else { return nil }
            return trimmed
        }
        guard allowImplicitScheme else { return nil }
        let looksLikeHost = trimmed.hasPrefix("localhost")
            || trimmed.contains(".")
        guard looksLikeHost, !trimmed.hasPrefix("/") else { return nil }
        let scheme = trimmed.hasPrefix("localhost") || trimmed.hasPrefix("127.0.0.1") ? "http://" : "https://"
        let candidate = scheme + trimmed
        guard let comps = URLComponents(string: candidate), let host = comps.host, !host.isEmpty else { return nil }
        return candidate
    }

    private static func localPath(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let path: String
        if trimmed.hasPrefix("file://"), let url = URL(string: trimmed), url.isFileURL {
            path = url.path
        } else if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
            path = (trimmed as NSString).expandingTildeInPath
        } else {
            return nil
        }
        return FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path).standardizedFileURL.path : nil
    }

    private static func stringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        if let str = value as? String, !str.isEmpty { return str }
        if let url = value as? URL { return url.absoluteString }
        return nil
    }

    private static func urlAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        if let url = value as? URL { return url.absoluteString }
        if let str = value as? String, !str.isEmpty { return str }
        return nil
    }

    private static func elementAttribute(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    private static func arrayAttribute(_ element: AXUIElement, _ attribute: String) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let array = value as? [Any] else {
            return nil
        }
        var result: [AXUIElement] = []
        result.reserveCapacity(array.count)
        for item in array {
            let cf = item as CFTypeRef
            if CFGetTypeID(cf) == AXUIElementGetTypeID() {
                result.append(unsafeBitCast(cf, to: AXUIElement.self))
            }
        }
        return result
    }
}
