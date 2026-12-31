import AppKit
import SwiftUI

struct MCPSettingsPane: View {
    @AppStorage(UpshotPreferences.agentServerEnabledKey) private var agentServerEnabled = true
    @State private var copiedSetup: Setup? = UpshotStorage.isRenderingStates && StateRenderer.scenario.contains("copied") ? .claudeCode : nil
    @State private var serverIsRunning = MCPSettingsPane.currentServerIsRunning
    @State private var cliStatus: CLISymlinkStatus = MCPSettingsPane.currentCLIStatus
    @State private var cliErrorMessage: String?

    private enum Setup: String, CaseIterable, Identifiable {
        case claudeCode = "Claude Code"
        case codex = "Codex"
        case json = "Other MCP clients"

        var id: Self { self }
    }

    private static let commandFieldMaximumWidth: CGFloat = 400

    private static var currentServerIsRunning: Bool {
        if UpshotStorage.isRenderingStates {
            return !StateRenderer.scenario.contains("failed")
        }
        return AgentServer.shared.isRunning
    }

    private static var currentCLIStatus: CLISymlinkStatus {
        if UpshotStorage.isRenderingStates {
            return .installed(
                url: CLISymlinkManager.defaultInstallURL,
                target: "/Applications/Upshot.app/Contents/MacOS/Upshot",
                matchesCurrentApp: true
            )
        }
        return CLISymlinkManager.status()
    }

    private var executablePath: String {
        Bundle.main.executableURL?.path ?? "/Applications/Upshot.app/Contents/MacOS/Upshot"
    }

    private func displayCommand(for setup: Setup) -> String {
        let quoted = "'\(executablePath.replacingOccurrences(of: "'", with: "'\\''"))'"
        switch setup {
        case .claudeCode:
            return "claude mcp add upshot -- \(quoted) \(AgentSocket.relayArgument)"
        case .codex:
            return "codex mcp add upshot -- \(quoted) \(AgentSocket.relayArgument)"
        case .json:
            return mcpJSONConfig.compactString
        }
    }

    private func clipboardPayload(for setup: Setup) -> String {
        switch setup {
        case .claudeCode, .codex:
            return displayCommand(for: setup)
        case .json:
            return mcpJSONConfig.prettyString
        }
    }

    private var mcpJSONConfig: JSONValue {
        [
            "mcpServers": [
                "upshot": [
                    "command": .string(executablePath),
                    "args": [.string(AgentSocket.relayArgument)],
                ],
            ],
        ]
    }

    var body: some View {
        InterfaceFormPage {
            InterfaceSection("CLI & MCP Server") {
                InterfaceToggleRow("Allow CLI & AI agents", isOn: $agentServerEnabled)
                .onChange(of: agentServerEnabled) { _, _ in
                    AgentServer.shared.updateForPreference()
                    serverIsRunning = Self.currentServerIsRunning
                }
                if agentServerEnabled {
                    InterfaceRow("Server") {
                        serverStatus
                    }
                    .transition(.blurPop)
                }
            }

            InterfaceSection(
                "Command-Line Tool",
                footer: cliFooterText,
                footerIsCritical: cliErrorMessage != nil
            ) {
                InterfaceRow("upshot CLI") {
                    HStack(spacing: Space.m) {
                        cliStatusView
                        cliActionButtons
                    }
                }
            }

            if agentServerEnabled {
                InterfaceSection(
                    "Connect an MCP Agent",
                    footer: "Agents start Upshot in the background when they need it."
                ) {
                    ForEach(Setup.allCases) { setup in
                        InterfaceRow(setup.rawValue) {
                            HStack(spacing: Space.m) {
                                commandField(for: setup)
                                copyButton(for: setup)
                            }
                        }
                    }
                }
                .transition(.blurPop)
            }
        }
        .motion(value: agentServerEnabled)
        .onAppear {
            serverIsRunning = Self.currentServerIsRunning
            cliStatus = Self.currentCLIStatus
        }
    }

    private var cliFooterText: String {
        if let cliErrorMessage {
            return cliErrorMessage
        }
        switch cliStatus {
        case .installed(let url, _, let matches):
            if matches {
                return "Linked at \(url.abbreviatedPath). Add \(url.deletingLastPathComponent().abbreviatedPath) to PATH if `upshot` is not found."
            }
            return "Linked at \(url.abbreviatedPath) to another Upshot build. Click Reinstall to point to this app."
        case .notInstalled(let url):
            return "Creates a symlink at \(url.abbreviatedPath) to run `upshot` from Terminal."
        case .occupied(let url, _):
            return "An unrelated file already exists at \(url.abbreviatedPath). Inspect or remove it before installing."
        }
    }

    private var cliStatusView: some View {
        HStack(spacing: Space.xs) {
            switch cliStatus {
            case .installed(_, _, true):
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Palette.success)
                Text("Installed")
                    .foregroundStyle(Palette.secondaryLabel)
            case .installed(_, _, false):
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Palette.warning)
                Text("Different build")
                    .foregroundStyle(Palette.secondaryLabel)
            case .notInstalled:
                Text("Not installed")
                    .foregroundStyle(Palette.secondaryLabel)
            case .occupied:
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Palette.destructiveLabel)
                Text("Path occupied")
                    .foregroundStyle(Palette.destructiveLabel)
            }
        }
        .font(.dsBody)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var cliActionButtons: some View {
        switch cliStatus {
        case .installed(_, _, true):
            Button("Uninstall", action: uninstallCLI)
        case .installed(_, _, false):
            Button("Reinstall", action: installCLI)
            Button("Uninstall", action: uninstallCLI)
        case .notInstalled:
            Button("Install CLI", action: installCLI)
        case .occupied:
            Button("Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([cliStatus.url])
            }
        }
    }

    private func installCLI() {
        do {
            let installed = try CLISymlinkManager.install()
            cliErrorMessage = nil
            cliStatus = Self.currentCLIStatus
            AppLog.event("automation", "cli_symlink_installed", fields: ["path": installed.path])
        } catch {
            cliErrorMessage = error.localizedDescription
            cliStatus = Self.currentCLIStatus
            AppLog.event("automation", "cli_symlink_install_failed", fields: ["error": AppLog.error(error)])
        }
    }

    private func uninstallCLI() {
        do {
            try CLISymlinkManager.uninstall()
            cliErrorMessage = nil
            cliStatus = Self.currentCLIStatus
            AppLog.event("automation", "cli_symlink_uninstalled")
        } catch {
            cliErrorMessage = error.localizedDescription
            cliStatus = Self.currentCLIStatus
            AppLog.event("automation", "cli_symlink_uninstall_failed", fields: ["error": AppLog.error(error)])
        }
    }

    private var serverStatus: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: serverIsRunning ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(serverIsRunning ? Palette.success : Palette.destructiveLabel)
            Text(serverIsRunning ? "Running" : "Could not start")
                .foregroundStyle(serverIsRunning ? Palette.secondaryLabel : Palette.destructiveLabel)
        }
        .font(.dsBody)
        .accessibilityElement(children: .combine)
    }

    private func commandField(for setup: Setup) -> some View {
        let command = displayCommand(for: setup)
        return Text(command)
            .font(.dsCaption.monospaced())
            .foregroundStyle(Palette.secondaryLabel)
            .lineLimit(1)
            .truncationMode(.middle)
            .textSelection(.enabled)
            .frame(maxWidth: Self.commandFieldMaximumWidth, alignment: .leading)
            .interfaceFieldChrome()
            .help(clipboardPayload(for: setup))
            .layoutPriority(1)
    }

    private func copyButton(for setup: Setup) -> some View {
        let isCopied = copiedSetup == setup
        return Button {
            copy(setup)
        } label: {
            ZStack {
                Label("Copied", systemImage: "checkmark").hidden()
                Label(isCopied ? "Copied" : "Copy", systemImage: isCopied ? "checkmark" : "doc.on.doc")
            }
        }
        .accessibilityLabel(isCopied ? "Copied \(setup.rawValue) setup" : "Copy \(setup.rawValue) setup")
    }

    private func copy(_ setup: Setup) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(clipboardPayload(for: setup), forType: .string)
        copiedSetup = setup
        AppLog.event("automation", "agent_setup_copied", fields: ["client": setup.rawValue])
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if copiedSetup == setup { copiedSetup = nil }
        }
    }
}
