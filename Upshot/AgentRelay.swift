import AppKit
import Darwin
import Foundation

nonisolated enum UpshotApplicationBundle {
    static let resolved: Bundle = {
        guard let executableURL = Bundle.main.executableURL?.resolvingSymlinksInPath() else {
            return Bundle.main
        }
        let bundleURL = executableURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        guard bundleURL.pathExtension == "app", let bundle = Bundle(url: bundleURL) else {
            return Bundle.main
        }
        return bundle
    }()
}

nonisolated enum AgentSocket {
    static let relayArgument = "--mcp"
    static let launchedByAgentArgument = "--launched-by-agent"

    static var url: URL {
        UpshotStorage.applicationSupportDirectory.appendingPathComponent(socketFileName)
    }

    private static var socketFileName: String {
        let bundleID = UpshotApplicationBundle.resolved.bundleIdentifier ?? ""
        guard bundleID != "co.chrisyork.upshot",
              let suffix = bundleID.split(separator: ".").last, !suffix.isEmpty else {
            return "agent.sock"
        }
        return "agent-\(suffix).sock"
    }

    static func address(for path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: bytes)
            buffer[bytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return address
    }

    static func connect(to targetURL: URL? = nil) -> Int32? {
        guard var address = address(for: (targetURL ?? url).path) else { return nil }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            close(fd)
            return nil
        }
        return fd
    }

    @discardableResult
    static func writeAll(_ data: Data, to fd: Int32) -> Bool {
        data.withUnsafeBytes { buffer in
            guard var pointer = buffer.baseAddress else { return true }
            var remaining = buffer.count
            while remaining > 0 {
                let written = write(fd, pointer, remaining)
                if written <= 0 {
                    if errno == EINTR { continue }
                    return false
                }
                remaining -= written
                pointer += written
            }
            return true
        }
    }
    struct ConnectionResult: Sendable {
        let descriptor: Int32?
        let errorMessage: String
    }

    static func connectOrLaunch(to targetURL: URL? = nil, allowLaunch: Bool = true) -> ConnectionResult {
        let resolvedURL = targetURL ?? url
        if let fd = connect(to: resolvedURL) {
            return ConnectionResult(descriptor: fd, errorMessage: "")
        }
        guard allowLaunch else {
            return ConnectionResult(
                descriptor: nil,
                errorMessage: "Cannot connect to Upshot. Open the app and enable Allow CLI & AI agents in Settings → CLI & MCP. Use --dev for Upshot Dev."
            )
        }
        let matchesCurrentBundle = resolvedURL.standardizedFileURL == url.standardizedFileURL
        guard matchesCurrentBundle else {
            return ConnectionResult(
                descriptor: nil,
                errorMessage: "Cannot connect to socket at \(resolvedURL.path). Open the target Upshot app and enable Allow CLI & AI agents in Settings → CLI & MCP."
            )
        }

        let bundleID = UpshotApplicationBundle.resolved.bundleIdentifier ?? "co.chrisyork.upshot"
        let alreadyRunning = !NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleID).isEmpty
        if !alreadyRunning {
            launchApp()
        }
        let deadline = Date().addingTimeInterval(alreadyRunning ? 2 : 30)
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.2)
            if let fd = connect(to: resolvedURL) {
                return ConnectionResult(descriptor: fd, errorMessage: "")
            }
        }
        let reason = alreadyRunning
            ? "Upshot is running but its agent server is off. Turn on \"Allow CLI & AI agents\" in Upshot Settings → CLI & MCP."
            : "Upshot could not be opened."
        return ConnectionResult(descriptor: nil, errorMessage: reason)
    }

    static func launchApp() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.arguments = [launchedByAgentArgument]
        let done = DispatchSemaphore(value: 0)
        NSWorkspace.shared.openApplication(at: UpshotApplicationBundle.resolved.bundleURL, configuration: configuration) { _, _ in
            done.signal()
        }
        _ = done.wait(timeout: .now() + 30)
    }
}

nonisolated enum AgentRelay {
    static var isRequested: Bool {
        CommandLine.arguments.contains(AgentSocket.relayArgument)
    }

    static func run() -> Never {
        signal(SIGPIPE, SIG_IGN)
        let relay = Connection()
        while let line = readLine(strippingNewline: true) {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if !relay.forward(line) {
                replyError(to: line, reason: relay.unavailableReason)
            }
        }
        exit(0)
    }

    private static func replyError(to line: String, reason: String) {
        guard let message = try? JSONValue.decoder.decode(JSONValue.self, from: Data(line.utf8)),
              let id = message["id"], message["method"] != nil else {
            return
        }
        replyError(id: id, reason: reason)
    }

    private static func replyError(id: JSONValue, reason: String) {
        let response: JSONValue = [
            "jsonrpc": "2.0",
            "id": id,
            "error": ["code": -32000, "message": .string(reason)],
        ]
        if let data = try? response.encodedLine() {
            Stdout.write(data)
        }
    }

    private enum Stdout {
        private static let lock = NSLock()

        static func write(_ data: Data) {
            lock.withLock { _ = AgentSocket.writeAll(data, to: STDOUT_FILENO) }
        }
    }

    private final class Connection: @unchecked Sendable {
        private let lock = NSLock()
        private var fd: Int32 = -1
        private var pendingRequestIDs: [JSONValue] = []
        private(set) var unavailableReason = "Upshot is not running."

        func forward(_ line: String) -> Bool {
            var data = Data(line.utf8)
            data.append(0x0A)
            let requestID = Self.extractRequestID(from: data)
            for _ in 0..<2 {
                guard let fd = currentOrNewSocket() else { return false }
                if let requestID {
                    lock.withLock { pendingRequestIDs.append(requestID) }
                }
                if AgentSocket.writeAll(data, to: fd) { return true }
                if let requestID {
                    lock.withLock {
                        if let index = pendingRequestIDs.lastIndex(of: requestID) {
                            pendingRequestIDs.remove(at: index)
                        }
                    }
                }
                drop(fd, failPending: true)
            }
            return false
        }

        private static func extractRequestID(from data: Data) -> JSONValue? {
            guard let message = try? JSONValue.decoder.decode(JSONValue.self, from: data),
                  message["method"] != nil,
                  let id = message["id"], id != .null else {
                return nil
            }
            return id
        }

        private static func extractResponseID(from line: Data) -> JSONValue? {
            guard let message = try? JSONValue.decoder.decode(JSONValue.self, from: line),
                  message["method"] == nil,
                  let id = message["id"], id != .null else {
                return nil
            }
            return id
        }

        private func currentOrNewSocket() -> Int32? {
            if let fd = lock.withLock({ fd >= 0 ? fd : nil }) { return fd }
            guard let fd = openSocket() else { return nil }
            lock.withLock { self.fd = fd }
            let reader = Thread { [weak self] in self?.pump(from: fd) }
            reader.name = "Upshot MCP relay"
            reader.start()
            return fd
        }

        private func drop(_ dead: Int32, failPending: Bool) {
            let orphaned: [JSONValue] = lock.withLock {
                guard fd == dead else { return [] }
                close(fd)
                fd = -1
                guard failPending else { return [] }
                let ids = pendingRequestIDs
                pendingRequestIDs.removeAll()
                return ids
            }
            for id in orphaned {
                AgentRelay.replyError(id: id, reason: "Upshot disconnected before completing the request.")
            }
        }

        private func pump(from fd: Int32) {
            var pending = Data()
            var chunk = [UInt8](repeating: 0, count: 64 * 1024)
            while true {
                let count = read(fd, &chunk, chunk.count)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { break }
                pending.append(contentsOf: chunk[0..<count])
                while let newline = pending.firstIndex(of: 0x0A) {
                    let lineData = Data(pending[..<newline])
                    let lineWithNewline = Data(pending[...newline])
                    pending.removeSubrange(...newline)
                    if let responseID = Self.extractResponseID(from: lineData) {
                        lock.withLock {
                            if let index = pendingRequestIDs.firstIndex(of: responseID) {
                                pendingRequestIDs.remove(at: index)
                            }
                        }
                    }
                    Stdout.write(lineWithNewline)
                }
            }
            drop(fd, failPending: true)
        }

        private func openSocket() -> Int32? {
            let result = AgentSocket.connectOrLaunch(allowLaunch: true)
            if let fd = result.descriptor {
                return fd
            }
            unavailableReason = result.errorMessage
            return nil
        }
    }
}
