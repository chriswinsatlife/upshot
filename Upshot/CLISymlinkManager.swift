import Foundation

nonisolated enum CLISymlinkStatus: Equatable, Sendable {
    case installed(url: URL, target: String, matchesCurrentApp: Bool)
    case notInstalled(destination: URL)
    case occupied(url: URL, existingTarget: String?)

    var isInstalled: Bool {
        if case .installed = self { return true }
        return false
    }

    var url: URL {
        switch self {
        case .installed(let url, _, _), .notInstalled(let url), .occupied(let url, _):
            url
        }
    }
}

nonisolated enum CLISymlinkError: LocalizedError {
    case executableUnavailable
    case occupied(URL)
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .executableUnavailable:
            "Could not locate the Upshot app executable."
        case .occupied(let url):
            "An existing file at \(url.path) is not an Upshot CLI symlink. Inspect or remove it before installing."
        case .failed(let message):
            message
        }
    }
}

nonisolated enum CLISymlinkManager {
    static var defaultInstallURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/bin/upshot", isDirectory: false)
    }

    static var candidateURLs: [URL] {
        [
            defaultInstallURL,
            URL(fileURLWithPath: "/usr/local/bin/upshot"),
            URL(fileURLWithPath: "/opt/homebrew/bin/upshot"),
        ]
    }

    static var currentExecutableURL: URL? {
        UpshotApplicationBundle.resolved.executableURL
    }

    static func status(at destination: URL? = nil) -> CLISymlinkStatus {
        let currentTarget = currentExecutableURL?.standardizedFileURL.path
        if let destination {
            return inspect(destination, currentTarget: currentTarget)
        }
        for candidate in candidateURLs {
            let state = inspect(candidate, currentTarget: currentTarget)
            if case .installed = state {
                return state
            }
        }
        return inspect(defaultInstallURL, currentTarget: currentTarget)
    }

    @discardableResult
    static func install(at destination: URL = defaultInstallURL, force: Bool = false) throws -> URL {
        guard let executable = currentExecutableURL else {
            throw CLISymlinkError.executableUnavailable
        }
        let targetPath = executable.standardizedFileURL.path
        let fileManager = FileManager.default
        let directory = destination.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        switch inspect(destination, currentTarget: targetPath) {
        case .installed(_, _, true):
            return destination
        case .installed:
            try fileManager.removeItem(at: destination)
        case .occupied:
            guard force else { throw CLISymlinkError.occupied(destination) }
            try fileManager.removeItem(at: destination)
        case .notInstalled:
            break
        }

        try fileManager.createSymbolicLink(atPath: destination.path, withDestinationPath: targetPath)
        return destination
    }

    static func uninstall(at destination: URL? = nil) throws {
        let state = status(at: destination)
        guard case .installed(let url, _, _) = state else { return }
        try FileManager.default.removeItem(at: url)
    }

    static func isDirectoryOnPATH(_ directory: URL) -> Bool {
        let normalized = directory.standardizedFileURL.path
        let rawPATH = ProcessInfo.processInfo.environment["PATH"] ?? ""
        return rawPATH.split(separator: ":").contains { entry in
            URL(fileURLWithPath: (String(entry) as NSString).expandingTildeInPath).standardizedFileURL.path == normalized
        }
    }

    private static func inspect(_ url: URL, currentTarget: String?) -> CLISymlinkStatus {
        let fileManager = FileManager.default
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path) else {
            return .notInstalled(destination: url)
        }
        let type = attributes[.type] as? FileAttributeType
        if type == .typeSymbolicLink, let target = try? fileManager.destinationOfSymbolicLink(atPath: url.path) {
            let resolvedTarget = URL(fileURLWithPath: target, relativeTo: url.deletingLastPathComponent()).standardizedFileURL.path
            if isUpshotExecutablePath(resolvedTarget) {
                return .installed(url: url, target: resolvedTarget, matchesCurrentApp: currentTarget == resolvedTarget)
            }
            return .occupied(url: url, existingTarget: resolvedTarget)
        }
        return .occupied(url: url, existingTarget: nil)
    }

    private static func isUpshotExecutablePath(_ path: String) -> Bool {
        path.hasSuffix("/Contents/MacOS/Upshot") || path.hasSuffix("/Contents/MacOS/Upshot Dev")
    }
}
