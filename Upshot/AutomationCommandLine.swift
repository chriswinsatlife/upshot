import Darwin
import Foundation

nonisolated struct AutomationCommand {
    enum Mode {
        case request(method: String, parameters: JSONValue)
        case status
        case localMetadata(url: URL)
        case installCLI(destination: URL?, force: Bool)
        case uninstallCLI(destination: URL?)
        case completions(shell: String)
        case version
    }

    let mode: Mode
    let socketURL: URL
    let timeout: TimeInterval
    let printsJSON: Bool
    let allowsLaunch: Bool
    let writesToStdout: Bool

    init(arguments: [String]) throws {
        var values = arguments
        var positional: [String] = []
        var parameters: [String: JSONValue] = [:]
        var socketURL = AgentSocket.url
        var timeout: TimeInterval = 300
        var printsJSON = false
        var allowsLaunch: Bool? = nil
        var force = false
        var installPath: URL? = nil
        var writesToStdout = false
        var kindFilter: String? = nil
        var queryFilter: String? = nil
        var limitFilter: Int? = nil
        var domainFilter: String? = nil
        var repoFilter: String? = nil
        var branchFilter: String? = nil
        var categoryFilter: String? = nil
        var sinceFilter: String? = nil
        var untilFilter: String? = nil
        var hasURLFilter: Bool? = nil
        var rawOutputPath: String? = nil

        while !values.isEmpty {
            let argument = values.removeFirst()
            switch argument {
            case "--version", "-v":
                self.mode = .version
                self.socketURL = socketURL
                self.timeout = timeout
                self.printsJSON = printsJSON
                self.allowsLaunch = false
                self.writesToStdout = false
                return
            case "--dev":
                socketURL = AgentSocket.url.deletingLastPathComponent().appendingPathComponent("agent-dev.sock")
            case "--json":
                printsJSON = true
            case "--no-launch":
                allowsLaunch = false
            case "--launch":
                allowsLaunch = true
            case "--overwrite", "-f":
                force = true
                parameters["overwrite"] = .string("true")
            case "--force":
                force = true
            case "--clipboard":
                parameters["clipboard"] = .string("true")
            case "--wait":
                parameters["wait"] = .string("true")
            case "--has-url":
                hasURLFilter = true
            case "--output", "--path", "--delay", "--value", "--timeout", "--socket",
                 "--display", "--window", "--app", "--rect", "--countdown",
                 "--kind", "--query", "--limit", "--domain", "--repo", "--branch",
                 "--category", "--since", "--until":
                guard !values.isEmpty else { throw AutomationError.message("Missing value for \(argument).") }
                let value = values.removeFirst()
                switch argument {
                case "--timeout":
                    guard let seconds = Double(value), seconds.isFinite, seconds > 0 else {
                        throw AutomationError.message("Timeout must be a positive number of seconds.")
                    }
                    timeout = seconds
                case "--socket":
                    socketURL = URL(fileURLWithPath: (value as NSString).expandingTildeInPath)
                case "--kind":
                    kindFilter = value
                case "--query":
                    queryFilter = value
                case "--domain":
                    domainFilter = value
                case "--repo":
                    repoFilter = value
                case "--branch":
                    branchFilter = value
                case "--category":
                    categoryFilter = value
                case "--since":
                    sinceFilter = value
                case "--until":
                    untilFilter = value
                case "--limit":
                    guard let parsed = Int(value), parsed > 0 else {
                        throw AutomationError.message("Limit must be a positive integer.")
                    }
                    limitFilter = parsed
                case "--output":
                    guard parameters["output"] == nil && !writesToStdout else {
                        throw AutomationError.message("Duplicate option: --output")
                    }
                    if value == "-" {
                        writesToStdout = true
                    } else {
                        let expanded = URL(fileURLWithPath: (value as NSString).expandingTildeInPath).path
                        rawOutputPath = expanded
                        parameters["output"] = .string(expanded)
                    }
                case "--path":
                    let resolved = URL(fileURLWithPath: (value as NSString).expandingTildeInPath)
                    installPath = resolved
                    guard parameters["path"] == nil else {
                        throw AutomationError.message("Duplicate option: --path")
                    }
                    parameters["path"] = .string(resolved.path)
                default:
                    let key = String(argument.dropFirst(2))
                    guard parameters[key] == nil else { throw AutomationError.message("Duplicate option: \(argument)") }
                    parameters[key] = .string(value)
                }
            default:
                guard !argument.hasPrefix("-") else { throw AutomationError.message("Unknown option: \(argument)") }
                positional.append(argument)
            }
        }

        self.socketURL = socketURL
        self.timeout = timeout
        self.printsJSON = printsJSON
        self.writesToStdout = writesToStdout

        let hasLibraryFilters = kindFilter != nil || queryFilter != nil || limitFilter != nil
            || domainFilter != nil || repoFilter != nil || branchFilter != nil
            || categoryFilter != nil || sinceFilter != nil || untilFilter != nil || hasURLFilter != nil

        func buildLibraryParams(mode: String, positionalArg: String? = nil) -> JSONValue {
            var libraryParams: [String: JSONValue] = ["mode": .string(mode)]
            if let kindFilter { libraryParams["kind"] = .string(kindFilter) }
            if let query = queryFilter ?? (mode == "search" ? positionalArg : nil) {
                libraryParams["query"] = .string(query)
            }
            if let app = parameters["app"]?.stringValue { libraryParams["app"] = .string(app) }
            if let domainFilter { libraryParams["domain"] = .string(domainFilter) }
            if let repoFilter { libraryParams["repo"] = .string(repoFilter) }
            if let branchFilter { libraryParams["branch"] = .string(branchFilter) }
            if let categoryFilter { libraryParams["category"] = .string(categoryFilter) }
            if let sinceFilter { libraryParams["since"] = .string(sinceFilter) }
            if let untilFilter { libraryParams["until"] = .string(untilFilter) }
            if let hasURLFilter { libraryParams["has_url"] = .bool(hasURLFilter) }
            if let limitFilter { libraryParams["limit"] = .number(Double(limitFilter)) }
            if mode == "similar" || mode == "metadata", let positionalArg {
                libraryParams["capture"] = .string(positionalArg)
            }
            if mode == "sync-markdown", let rawOutputPath {
                libraryParams["output"] = .string(rawOutputPath)
            }
            return .object(libraryParams)
        }

        switch positional {
        case ["status"]:
            guard parameters.isEmpty, !hasLibraryFilters else {
                throw AutomationError.message("The status command takes no action parameters.")
            }
            self.mode = .status
            self.allowsLaunch = allowsLaunch ?? false
        case ["install-cli"]:
            self.mode = .installCLI(destination: installPath, force: force)
            self.allowsLaunch = false
        case ["uninstall-cli"]:
            self.mode = .uninstallCLI(destination: installPath)
            self.allowsLaunch = false
        case ["completions"]:
            self.mode = .completions(shell: "zsh")
            self.allowsLaunch = false
        case let args where args.count == 2 && args[0] == "completions":
            self.mode = .completions(shell: args[1].lowercased())
            self.allowsLaunch = false
        case ["actions"]:
            guard parameters.isEmpty, !hasLibraryFilters else {
                throw AutomationError.message("The actions command takes no action parameters.")
            }
            self.mode = .request(method: "upshot/actions", parameters: [:])
            self.allowsLaunch = allowsLaunch ?? true
        case let args where args.count >= 2 && args[0] == "library" && ["list", "latest", "search"].contains(args[1]):
            let extraQuery = args.count > 2 ? args.dropFirst(2).joined(separator: " ") : nil
            let unexpectedKeys = Set(parameters.keys).subtracting(["app"])
            guard unexpectedKeys.isEmpty else {
                throw AutomationError.message("Unsupported options for library \(args[1]): \(unexpectedKeys.sorted().joined(separator: ", "))")
            }
            self.mode = .request(method: "upshot/library", parameters: buildLibraryParams(mode: args[1], positionalArg: extraQuery))
            self.allowsLaunch = allowsLaunch ?? true
        case let args where (args.count == 2 || args.count == 3) && args[0] == "library" && args[1] == "similar":
            let target = args.count == 3 ? args[2] : "latest_screenshot"
            self.mode = .request(method: "upshot/library", parameters: buildLibraryParams(mode: "similar", positionalArg: target))
            self.allowsLaunch = allowsLaunch ?? true
        case let args where (args.count == 2 || args.count == 3) && args[0] == "library" && args[1] == "metadata":
            let target = args.count == 3 ? args[2] : (installPath?.path ?? "latest_screenshot")
            let expanded = (target as NSString).expandingTildeInPath
            if FileManager.default.fileExists(atPath: expanded) {
                self.mode = .localMetadata(url: URL(fileURLWithPath: expanded))
                self.allowsLaunch = false
            } else {
                self.mode = .request(method: "upshot/library", parameters: buildLibraryParams(mode: "metadata", positionalArg: target))
                self.allowsLaunch = allowsLaunch ?? true
            }
        case ["library", "sync-markdown"]:
            self.mode = .request(method: "upshot/library", parameters: buildLibraryParams(mode: "sync-markdown"))
            self.allowsLaunch = allowsLaunch ?? true
        default:
            guard positional.count == 2 else {
                throw AutomationError.message("Expected a command and action. Run upshot --help for usage.")
            }
            guard !hasLibraryFilters else {
                throw AutomationError.message("Search/filter options apply only to library list, latest, search, and similar.")
            }
            self.mode = .request(
                method: "upshot/perform",
                parameters: ["route": .string(positional.joined(separator: "/")), "parameters": .object(parameters)]
            )
            self.allowsLaunch = allowsLaunch ?? true
        }
    }
}

nonisolated enum AutomationCommandLine {
    static var isRequested: Bool {
        CommandLine.arguments.contains("--cli") || URL(fileURLWithPath: CommandLine.arguments[0]).lastPathComponent == "upshot"
    }

    static let usage = """
    Usage: upshot <command> <action> [options]
           upshot status [--json]
           upshot actions [--json]
           upshot library search [QUERY] [--kind ...] [--app ...] [--domain ...] [--repo ...] [--branch ...] [--category ...] [--since ...] [--until ...] [--has-url] [--limit N] [--json]
           upshot library list|latest [--kind all|screenshots|recordings] [--app ...] [--domain ...] [--repo ...] [--category ...] [--query TEXT] [--limit N] [--json]
           upshot library similar [CAPTURE] [--kind all|screenshots|recordings] [--limit N] [--json]
           upshot library metadata [FILE|CAPTURE] [--json]
           upshot library sync-markdown [--output DIR] [--json]
           upshot install-cli [--path FILE] [--force]
           upshot uninstall-cli [--path FILE]
           upshot completions [zsh|bash|fish]

    Capture:   capture fullscreen|window|area|text|area-copy|area-save|area-upload|self-timer|previous-area|all-in-one|smart-element|scrolling
    Recording: recording picker|start|stop|toggle|pause|resume|restart|discard|toggle-pen|clear-pen
    Editor:    editor <action> [--path FILE] [--value VALUE]
    Selection: selection toggle-crosshair|toggle-magnifier
    Desktop:   desktop toggle-icons
    Library:   library open|screenshots|recordings|list|latest|search|similar|metadata|sync-markdown|restore-last|folder|history|copy-text|detect-codes
    Settings:  settings general|screenshots|video|overlay|mcp|cloud|about

    Capture & Recording Options:
      --output FILE|-   Write a capture to a PNG file (UTF-8 for text), or "-" for stdout.
      -f, --overwrite   Replace an existing file at --output.
      --clipboard       Also copy the captured screenshot or text to the clipboard.
      --display TARGET  Target display: 1-based index, "main", or display ID (headless).
      --window TARGET   Target window title substring or numeric window ID (headless).
      --app TARGET      Target application name/bundle ID (capture, recording, or library filter).
      --rect X,Y,W,H    Target rectangle in top-left screen points (headless).
      --delay SECONDS   Countdown delay for captures (0-3600).
      --countdown SEC   Countdown delay for recording start (0-3600).
      --wait            Wait for recording stop to finalize and print the project path.

    Editor & Library Search Options:
      --path FILE       Select an editor file, image to combine, or watermark image.
      --value VALUE     Set an editor style, numeric value, Boolean, or JSON settings.
      --kind KIND       Filter library results: all, screenshots, recordings.
      --query TEXT      Full-text BM25 query (OCR, AI title, keywords, visual description, colors, platform, URL, repo, app, transcript).
      --domain TEXT     Filter by captured website domain or URL substring.
      --repo TEXT       Filter by git repository name or path substring.
      --branch TEXT     Filter by git branch substring.
      --category CAT    Filter by category (code, design, website, document, chat, error, ...).
      --since DATE      Include captures on/after ISO-8601 date or relative duration (24h, 7d).
      --until DATE      Include captures on/before ISO-8601 date or relative duration.
      --has-url         Only include captures with a captured browser URL.
      --limit N         Maximum items returned (default 20).

    Connection & General Options:
      --dev             Connect to Upshot Dev (agent-dev.sock).
      --socket FILE     Connect to a specific Unix socket.
      --no-launch       Do not auto-launch Upshot if it is not running.
      --timeout SEC     Response timeout, default 300 seconds.
      --json            Print the structured JSON result.
      -v, --version     Print the Upshot version.
      -h, --help        Print this help without connecting to the app.

    Run `upshot actions` to list every route. Enable Allow CLI & AI agents in Settings → CLI & MCP.
    """

    static func run() -> Never {
        let arguments = Array(CommandLine.arguments.dropFirst()).filter { $0 != "--cli" }
        if arguments.isEmpty || arguments == ["--help"] || arguments == ["-h"] {
            print(usage)
            exit(0)
        }
        do {
            let command = try AutomationCommand(arguments: arguments)
            switch command.mode {
            case .version:
                let version = UpshotApplicationBundle.resolved.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
                let build = UpshotApplicationBundle.resolved.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
                print("Upshot \(version) (\(build))")
                exit(0)

            case .installCLI(let destination, let force):
                let target = destination ?? CLISymlinkManager.defaultInstallURL
                let installed = try CLISymlinkManager.install(at: target, force: force)
                print("Installed upshot CLI at \(installed.path)")
                if !CLISymlinkManager.isDirectoryOnPATH(installed.deletingLastPathComponent()) {
                    print("Add \(installed.deletingLastPathComponent().path) to your PATH to run `upshot` directly.")
                }
                exit(0)

            case .uninstallCLI(let destination):
                let before = CLISymlinkManager.status(at: destination)
                guard case .installed(let url, _, _) = before else {
                    print("upshot CLI is not installed.")
                    exit(0)
                }
                try CLISymlinkManager.uninstall(at: destination)
                print("Removed upshot CLI symlink at \(url.path)")
                exit(0)

            case .completions(let shell):
                print(try generateCompletions(shell: shell))
                exit(0)

            case .status:
                runStatus(command)

            case .localMetadata(let url):
                let metadata = ScreenshotMetadataWriter.read(at: url)
                print(metadata.prettyString)
                exit(0)

            case .request(let method, let parameters):
                let result = try request(method: method, parameters: parameters, command: command)
                try printResult(result, method: method, command: command)
                exit(0)
            }
        } catch {
            FileHandle.standardError.write(Data("upshot: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    private static func runStatus(_ command: AutomationCommand) -> Never {
        do {
            let result = try request(method: "upshot/status", parameters: [:], command: command)
            if command.printsJSON {
                var obj = result.objectValue ?? [:]
                obj["running"] = .bool(true)
                print(JSONValue.object(obj).prettyString)
            } else {
                let version = result["appVersion"]?.stringValue ?? "unknown"
                let build = result["buildNumber"]?.stringValue ?? ""
                let socket = result["socketPath"]?.stringValue ?? command.socketURL.path
                let exportDir = result["exportDirectory"]?.stringValue ?? ""
                let recordingState = result["recording"]?["state"]?.stringValue ?? "idle"
                let cliState = result["cli"]?["status"]?.stringValue ?? "unknown"
                let cliPath = result["cli"]?["path"]?.stringValue ?? ""
                let shots = result["library"]?["screenshots"]?.intValue ?? 0
                let recs = result["library"]?["recordings"]?.intValue ?? 0
                print("Status:     running (Upshot \(version)\(build.isEmpty ? "" : " (\(build))"))")
                print("Socket:     \(socket)")
                print("Recording:  \(recordingState)")
                print("Exports:    \(exportDir)")
                print("Library:    \(shots) screenshots, \(recs) recordings")
                print("CLI:        \(cliState)\(cliPath.isEmpty ? "" : " (\(cliPath))")")
            }
            exit(0)
        } catch {
            let cliStatus = CLISymlinkManager.status()
            if command.printsJSON {
                let offline: JSONValue = [
                    "running": false,
                    "socketPath": .string(command.socketURL.path),
                    "cliInstalled": .bool(cliStatus.isInstalled),
                    "cliPath": .string(cliStatus.url.path),
                    "error": .string(error.localizedDescription),
                ]
                print(offline.prettyString)
            } else {
                print("Status:     not connected (\(error.localizedDescription))")
                print("Socket:     \(command.socketURL.path)")
                print("CLI:        \(cliStatus.isInstalled ? "installed" : "not installed") (\(cliStatus.url.path))")
            }
            exit(1)
        }
    }

    private static func printResult(_ result: JSONValue, method: String, command: AutomationCommand) throws {
        if command.writesToStdout {
            if let text = result["text"]?.stringValue {
                _ = AgentSocket.writeAll(Data(text.utf8), to: STDOUT_FILENO)
                return
            }
            if let path = result["path"]?.stringValue {
                let data = try Data(contentsOf: URL(fileURLWithPath: path))
                _ = AgentSocket.writeAll(data, to: STDOUT_FILENO)
                return
            }
            throw AutomationError.message("The command produced no output to write to stdout.")
        }

        if command.printsJSON {
            print(result.prettyString)
            return
        }

        if method == "upshot/library" {
            if let captures = result["captures"]?.arrayValue ?? result["matches"]?.arrayValue {
                for item in captures {
                    let kind = item["kind"]?.stringValue ?? ""
                    let id = item["recordingId"]?.stringValue ?? item["id"]?.stringValue ?? ""
                    let name = item["aiTitle"]?.stringValue ?? item["name"]?.stringValue ?? ""
                    let context = [
                        item["source"]?["appName"]?.stringValue,
                        item["source"]?["domain"]?.stringValue,
                        item["source"]?["repoName"]?.stringValue,
                    ].compactMap { $0 }.joined(separator: " · ")
                    let path = item["path"]?.stringValue ?? ""
                    print("\(kind)\t\(id)\t\(name)\t\(context)\t\(path)")
                }
                return
            }
            if let directory = result["directory"]?.stringValue, let total = result["total"]?.intValue {
                let written = result["written"]?.intValue ?? 0
                let removed = result["removed"]?.intValue ?? 0
                print("Synced \(total) Markdown files to \(directory) (\(written) written, \(removed) removed)")
                return
            }
            if result["fileMetadata"] != nil {
                print(result.prettyString)
                return
            }
            guard let path = result["path"]?.stringValue else {
                throw AutomationError.message("No matching capture found in library.")
            }
            print(path)
            return
        }

        if let path = result["path"]?.stringValue {
            print(path)
        } else if let text = result["text"]?.stringValue {
            print(text)
        } else if let actions = result["actions"]?.arrayValue {
            for action in actions {
                print("\(action["route"]?.stringValue ?? "")\t\(action["title"]?.stringValue ?? "")")
            }
        } else {
            print(result["status"]?.stringValue ?? "completed")
        }
    }

    static func request(method: String, parameters: JSONValue, command: AutomationCommand) throws -> JSONValue {
        let connection = AgentSocket.connectOrLaunch(to: command.socketURL, allowLaunch: command.allowsLaunch)
        guard let descriptor = connection.descriptor else {
            throw AutomationError.message(connection.errorMessage)
        }
        defer { close(descriptor) }
        let message: JSONValue = ["jsonrpc": "2.0", "id": 1, "method": .string(method), "params": parameters]
        guard AgentSocket.writeAll(try message.encodedLine(), to: descriptor) else {
            throw AutomationError.message("The request could not be sent.")
        }
        let deadline = Date().addingTimeInterval(command.timeout)
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else {
                throw AutomationError.message("The request timed out. The app may still be completing the action; check before retrying.")
            }
            var descriptorState = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&descriptorState, 1, Int32(min(remaining * 1000, Double(Int32.max))))
            if ready < 0, errno == EINTR { continue }
            guard ready >= 0 else { throw AutomationError.message("The socket could not be read.") }
            guard ready > 0 else { continue }
            let count = read(descriptor, &chunk, chunk.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw AutomationError.message("Upshot disconnected before returning a result.") }
            buffer.append(contentsOf: chunk[..<count])
            while let newline = buffer.firstIndex(of: 0x0A) {
                let line = Data(buffer[..<newline])
                buffer.removeSubrange(...newline)
                let response = try JSONValue.decoder.decode(JSONValue.self, from: line)
                guard response["id"] == .number(1) else { continue }
                if let error = response["error"] {
                    throw AutomationError.message(error["message"]?.stringValue ?? "Upshot rejected the action.")
                }
                guard let result = response["result"] else {
                    throw AutomationError.message("Upshot returned an invalid response.")
                }
                return result
            }
        }
    }

    private static func generateCompletions(shell: String) throws -> String {
        let grouped: [String: [String]] = MainActor.assumeIsolated {
            var map: [String: [String]] = [:]
            for action in CaptureHotkeyAction.allCases {
                let parts = action.route.split(separator: "/").map(String.init)
                guard parts.count == 2 else { continue }
                map[parts[0], default: []].append(parts[1])
            }
            map["library", default: []].append(contentsOf: ["list", "latest", "search", "similar", "metadata", "sync-markdown"])
            for key in map.keys {
                map[key] = Array(Set(map[key] ?? [])).sorted()
            }
            return map
        }
        let topCommands = (Array(grouped.keys) + ["status", "actions", "install-cli", "uninstall-cli", "completions"]).sorted()
        let flags = [
            "--output", "--overwrite", "-f", "--clipboard", "--display", "--window", "--app", "--rect",
            "--delay", "--countdown", "--wait", "--path", "--value", "--kind", "--query", "--domain",
            "--repo", "--branch", "--category", "--since", "--until", "--has-url", "--limit",
            "--dev", "--socket", "--no-launch", "--timeout", "--json", "--force", "--version", "--help",
        ]

        switch shell {
        case "zsh":
            var caseBranches = grouped.keys.sorted().map { cmd -> String in
                let subs = (grouped[cmd] ?? []).joined(separator: " ")
                return "        \(cmd)) compadd -- \(subs) ;;"
            }
            caseBranches.append("        completions) compadd -- zsh bash fish ;;")
            return """
            #compdef upshot
            _upshot() {
              local -a commands flags
              commands=(\(topCommands.joined(separator: " ")))
              flags=(\(flags.joined(separator: " ")))
              if (( CURRENT == 2 )); then
                compadd -- $commands
                return
              fi
              if (( CURRENT == 3 )); then
                case "$words[2]" in
            \(caseBranches.joined(separator: "\n"))
                esac
                return
              fi
              if [[ "$words[CURRENT]" == -* ]]; then
                compadd -- $flags
              else
                _files
              fi
            }
            compdef _upshot upshot
            """

        case "bash":
            var caseBranches = grouped.keys.sorted().map { cmd -> String in
                let subs = (grouped[cmd] ?? []).joined(separator: " ")
                return "      \(cmd)) COMPREPLY=($(compgen -W \"\(subs)\" -- \"$cur\")); return ;;"
            }
            caseBranches.append("      completions) COMPREPLY=($(compgen -W \"zsh bash fish\" -- \"$cur\")); return ;;")
            return """
            _upshot_completions() {
              local cur="${COMP_WORDS[COMP_CWORD]}"
              if [[ $COMP_CWORD -eq 1 ]]; then
                COMPREPLY=($(compgen -W "\(topCommands.joined(separator: " "))" -- "$cur"))
                return
              fi
              if [[ $COMP_CWORD -eq 2 ]]; then
                case "${COMP_WORDS[1]}" in
            \(caseBranches.joined(separator: "\n"))
                esac
              fi
              if [[ "$cur" == -* ]]; then
                COMPREPLY=($(compgen -W "\(flags.joined(separator: " "))" -- "$cur"))
              fi
            }
            complete -o default -F _upshot_completions upshot
            """

        case "fish":
            var lines = [
                "complete -c upshot -f",
                "complete -c upshot -n '__fish_use_subcommand' -a '\(topCommands.joined(separator: " "))'",
            ]
            for cmd in grouped.keys.sorted() {
                let subs = (grouped[cmd] ?? []).joined(separator: " ")
                lines.append("complete -c upshot -n '__fish_seen_subcommand_from \(cmd)' -a '\(subs)'")
            }
            lines.append("complete -c upshot -n '__fish_seen_subcommand_from completions' -a 'zsh bash fish'")
            return lines.joined(separator: "\n")

        default:
            throw AutomationError.message("Unsupported shell \"\(shell)\". Use zsh, bash, or fish.")
        }
    }
}
