
import Darwin
import Foundation

@MainActor
final class AgentServer {
    static let shared = AgentServer()

    static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var connections: [ObjectIdentifier: AgentConnection] = [:]

    private init() {}

    var isRunning: Bool { listenFD >= 0 }

    func updateForPreference() {
        if UpshotPreferences.agentServerEnabled {
            start()
        } else {
            stop()
        }
    }

    func start() {
        guard listenFD < 0 else { return }
        let url = AgentSocket.url
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        unlink(url.path)

        guard var address = AgentSocket.address(for: url.path) else {
            AppLog.event("automation", "agent_socket_path_too_long")
            return
        }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        let previousMask = umask(0o077)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        umask(previousMask)
        guard bound == 0, listen(fd, 8) == 0 else {
            AppLog.event("automation", "agent_socket_bind_failed", fields: ["errno": String(errno)])
            close(fd)
            return
        }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)

        listenFD = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.acceptPending() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        acceptSource = source
        AppLog.event("automation", "agent_server_listening")
    }

    func stop() {
        guard listenFD >= 0 else { return }
        acceptSource?.cancel()
        acceptSource = nil
        listenFD = -1
        unlink(AgentSocket.url.path)
        for connection in connections.values {
            connection.close()
        }
        connections.removeAll()
    }

    private func acceptPending() {
        while true {
            let client = accept(listenFD, nil, nil)
            guard client >= 0 else { return }
            var uid: uid_t = 0
            var gid: gid_t = 0
            guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else {
                Darwin.close(client)
                continue
            }
            var on: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))

            let connection = AgentConnection(fd: client)
            let key = ObjectIdentifier(connection)
            let session = AgentSession(connection: connection)
            connection.onMessage = { message in
                Task { @MainActor in session.handle(message) }
            }
            connection.onClose = {
                Task { @MainActor in
                    session.cancelAll()
                    AgentServer.shared.connections.removeValue(forKey: key)
                }
            }
            connections[key] = connection
            connection.start()
        }
    }
}

nonisolated final class AgentConnection: @unchecked Sendable {
    private let fd: Int32
    private let queue = DispatchQueue(label: "co.chrisyork.upshot.agent-connection")
    private var readSource: DispatchSourceRead?
    private var buffer = Data()
    private var isClosed = false

    var onMessage: (@Sendable (JSONValue) -> Void)?
    var onClose: (@Sendable () -> Void)?

    init(fd: Int32) {
        self.fd = fd
    }

    func start() {
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.readAvailable() }
        source.setCancelHandler { [fd] in Darwin.close(fd) }
        source.resume()
        readSource = source
    }

    func send(_ message: JSONValue) {
        guard let data = try? message.encodedLine() else { return }
        queue.async { [weak self] in
            guard let self, !self.isClosed else { return }
            let flags = fcntl(self.fd, F_GETFL)
            _ = fcntl(self.fd, F_SETFL, flags & ~O_NONBLOCK)
            let ok = AgentSocket.writeAll(data, to: self.fd)
            _ = fcntl(self.fd, F_SETFL, flags)
            if !ok { self.closeOnQueue() }
        }
    }

    func close() {
        queue.async { [weak self] in self?.closeOnQueue() }
    }

    private func readAvailable() {
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = read(fd, &chunk, chunk.count)
            if count > 0 {
                buffer.append(contentsOf: chunk[0..<count])
                continue
            }
            if count < 0, errno == EAGAIN || errno == EINTR { break }
            closeOnQueue()
            return
        }
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard !line.isEmpty else { continue }
            if let message = try? JSONValue.decoder.decode(JSONValue.self, from: Data(line)) {
                onMessage?(message)
            } else {
                send(AgentSession.errorResponse(id: .null, code: -32700, message: "Parse error"))
            }
        }
    }

    private func closeOnQueue() {
        guard !isClosed else { return }
        isClosed = true
        readSource?.cancel()
        readSource = nil
        onClose?()
    }
}

@MainActor
final class AgentSession {
    private let connection: AgentConnection
    private var tasks: [JSONValue: Task<Void, Never>] = [:]

    init(connection: AgentConnection) {
        self.connection = connection
    }

    func cancelAll() {
        tasks.values.forEach { $0.cancel() }
        tasks.removeAll()
    }

    func handle(_ message: JSONValue) {
        guard let method = message["method"]?.stringValue else {
            return
        }
        let params = message["params"] ?? [:]
        guard let id = message["id"] else {
            handleNotification(method, params: params)
            return
        }

        switch method {
        case "initialize":
            reply(id, result: initializeResult(params))
        case "ping":
            reply(id, result: [:])
        case "upshot/actions":
            let actions = CaptureHotkeyAction.allCases.map { action -> JSONValue in
                ["route": .string(action.route), "title": .string(action.title)]
            }
            reply(id, result: ["actions": .array(actions)])
        case "upshot/status":
            reply(id, result: AgentResources.statusPayload())
        case "upshot/library":
            handleLibraryRequest(id: id, params: params)
        case "upshot/perform":
            performAutomation(id: id, params: params)
        case "tools/list":
            reply(id, result: ["tools": .array(AgentTools.definitions)])
        case "resources/list":
            reply(id, result: ["resources": .array(AgentResources.list())])
        case "resources/templates/list":
            reply(id, result: ["resourceTemplates": .array(AgentResources.templates)])
        case "resources/read":
            readResource(id: id, params: params)
        case "prompts/list":
            reply(id, result: ["prompts": []])
        case "tools/call":
            callTool(id: id, params: params)
        default:
            connection.send(Self.errorResponse(id: id, code: -32601, message: "Method not found: \(method)"))
        }
    }

    private func performAutomation(id: JSONValue, params: JSONValue) {
        tasks[id] = Task { [weak self] in
            do {
                guard let route = params["route"]?.stringValue,
                      let values = params["parameters"]?.objectValue else {
                    throw AutomationError.message("An action route and parameters object are required.")
                }
                var parameters: [String: String] = [:]
                for (key, value) in values {
                    guard let value = value.stringValue else { throw AutomationError.message("Action parameters must be strings.") }
                    parameters[key] = value
                }
                let result = try await AutomationURLRouter.perform(route: route, parameters: parameters)
                self?.reply(id, result: result)
            } catch {
                self?.connection.send(Self.errorResponse(id: id, code: -32001, message: error.localizedDescription))
            }
            self?.tasks.removeValue(forKey: id)
        }
    }

    private func handleLibraryRequest(id: JSONValue, params: JSONValue) {
        tasks[id] = Task { [weak self] in
            do {
                let mode = params["mode"]?.stringValue ?? "list"
                switch mode {
                case "similar":
                    let target = params["capture"]?.stringValue ?? "latest_screenshot"
                    let kind = params["kind"]?.stringValue
                    let limit = params["limit"]?.intValue ?? 10
                    let payload = try await AgentResources.similarCaptures(identifier: target, kind: kind, limit: limit)
                    guard !Task.isCancelled else { return }
                    self?.reply(id, result: payload)
                case "metadata":
                    let target = params["capture"]?.stringValue ?? "latest_screenshot"
                    await CaptureLibraryIndex.shared.ensureLoaded()
                    let item = try AgentResources.findCapture(identifier: target)
                    var summary = AgentResources.captureSummary(for: item).objectValue ?? [:]
                    if !item.isVideo {
                        summary["fileMetadata"] = ScreenshotMetadataWriter.read(at: item.url)
                    }
                    guard !Task.isCancelled else { return }
                    self?.reply(id, result: .object(summary))
                case "sync-markdown":
                    await CaptureSearchCoordinator.syncNow()
                    let records = CaptureSearchCoordinator.snapshotRecords()
                    let directory: URL
                    if let custom = params["output"]?.stringValue, !custom.isEmpty {
                        directory = URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
                    } else {
                        directory = CaptureMarkdownMirror.defaultDirectory
                    }
                    let summary = try CaptureMarkdownMirror.sync(records: records, to: directory)
                    guard !Task.isCancelled else { return }
                    self?.reply(id, result: summary.jsonValue)
                default:
                    let payload = await AgentResources.libraryPayload(
                        mode: mode,
                        kind: params["kind"]?.stringValue,
                        query: params["query"]?.stringValue,
                        app: params["app"]?.stringValue,
                        domain: params["domain"]?.stringValue,
                        repo: params["repo"]?.stringValue,
                        branch: params["branch"]?.stringValue,
                        category: params["category"]?.stringValue,
                        since: params["since"]?.stringValue,
                        until: params["until"]?.stringValue,
                        hasURL: params["has_url"]?.boolValue,
                        limit: params["limit"]?.intValue ?? 20
                    )
                    guard !Task.isCancelled else { return }
                    self?.reply(id, result: payload)
                }
            } catch is CancellationError {
                return
            } catch {
                self?.connection.send(Self.errorResponse(id: id, code: -32001, message: error.localizedDescription))
            }
            self?.tasks.removeValue(forKey: id)
        }
    }

    private func readResource(id: JSONValue, params: JSONValue) {
        tasks[id] = Task { [weak self] in
            do {
                guard let uri = params["uri"]?.stringValue, !uri.isEmpty else {
                    self?.connection.send(Self.errorResponse(id: id, code: -32602, message: "Missing required resource uri."))
                    self?.tasks.removeValue(forKey: id)
                    return
                }
                let contents = try await AgentResources.read(uri: uri)
                guard !Task.isCancelled else { return }
                self?.reply(id, result: ["contents": .array(contents)])
            } catch is CancellationError {
                return
            } catch {
                self?.connection.send(Self.errorResponse(id: id, code: -32002, message: error.localizedDescription))
            }
            self?.tasks.removeValue(forKey: id)
        }
    }

    private func handleNotification(_ method: String, params: JSONValue) {
        if method == "notifications/cancelled", let requestID = params["requestId"] {
            tasks.removeValue(forKey: requestID)?.cancel()
        }
    }

    private func initializeResult(_ params: JSONValue) -> JSONValue {
        let requested = params["protocolVersion"]?.stringValue ?? ""
        let version = AgentServer.protocolVersions.contains(requested)
            ? requested
            : AgentServer.protocolVersions[0]
        let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return [
            "protocolVersion": .string(version),
            "capabilities": [
                "tools": ["listChanged": false],
                "resources": ["listChanged": false],
            ],
            "serverInfo": ["name": "upshot", "title": "Upshot", "version": .string(appVersion)],
            "instructions": .string(AgentTools.instructions),
        ]
    }

    private func callTool(id: JSONValue, params: JSONValue) {
        let name = params["name"]?.stringValue ?? ""
        let arguments = params["arguments"] ?? [:]
        let progressToken = params["_meta"]?["progressToken"]
        let connection = connection
        let progress: AgentProgress = { fraction, message in
            guard let progressToken else { return }
            var params: [String: JSONValue] = [
                "progressToken": progressToken,
                "progress": .number(fraction),
                "total": 1,
            ]
            if let message { params["message"] = .string(message) }
            connection.send(["jsonrpc": "2.0", "method": "notifications/progress", "params": .object(params)])
        }

        tasks[id] = Task { [weak self] in
            let result: JSONValue
            do {
                let content = try await AgentTools.call(name, arguments: arguments, progress: progress)
                var payload: [String: JSONValue] = ["content": .array(content)]
                if let structured = Self.extractStructuredContent(from: content) {
                    payload["structuredContent"] = structured
                }
                result = .object(payload)
            } catch is CancellationError {
                result = Self.toolError("Cancelled.")
            } catch {
                result = Self.toolError(error.localizedDescription)
            }
            guard !Task.isCancelled else { return }
            self?.reply(id, result: result)
            self?.tasks.removeValue(forKey: id)
        }
    }

    private static func extractStructuredContent(from content: [JSONValue]) -> JSONValue? {
        for item in content.reversed() {
            guard item["type"]?.stringValue == "text",
                  let raw = item["text"]?.stringValue,
                  raw.hasPrefix("{"),
                  let decoded = try? JSONValue.decoder.decode(JSONValue.self, from: Data(raw.utf8)),
                  case .object = decoded else {
                continue
            }
            return decoded
        }
        return nil
    }

    private func reply(_ id: JSONValue, result: JSONValue) {
        connection.send(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private static func toolError(_ message: String) -> JSONValue {
        ["content": [["type": "text", "text": .string(message)]], "isError": true]
    }

    nonisolated static func errorResponse(id: JSONValue, code: Int, message: String) -> JSONValue {
        ["jsonrpc": "2.0", "id": id, "error": ["code": .number(Double(code)), "message": .string(message)]]
    }
}

typealias AgentProgress = @MainActor (_ fraction: Double, _ message: String?) -> Void
