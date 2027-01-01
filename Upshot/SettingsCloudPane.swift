import AppKit
import SwiftUI

struct CloudSettingsPane: View {
    @State private var store = CloudCredentialStore.shared

    @State private var workerURL = ""
    @State private var uploadToken = ""

    @State private var workerStatus: SettingsConnectionStatus = .unchecked
    @State private var verificationTask: Task<Void, Never>?
    @State private var verificationGeneration = 0
    @State private var isLoading = true
    @State private var tokenRevealed = false
    @State private var tokenCopied = false

    @State private var deployedWorkerVersion: String?
    @State private var latestWorkerVersion: String?

    @FocusState private var focusedCredentialField: CredentialField?

    private static let versionManifestURL = "https://raw.githubusercontent.com/chriswinsatlife/upshot/main/share_worker/version.json"

    private var isWorkerOutdated: Bool {
        guard let deployed = deployedWorkerVersion, let latest = latestWorkerVersion else {
            return false
        }
        return Self.isVersion(deployed, olderThan: latest)
    }

    private var isWorkerConfigured: Bool {
        !workerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && !uploadToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var workerSectionFooter: String? {
        if let failure = workerStatus.failureMessage {
            return failure
        }
        if !isWorkerConfigured {
            return "Deploy share_worker, then paste the Worker URL and upload token above."
        }
        return nil
    }

    var body: some View {
        InterfaceFormPage {
            InterfaceSection(
                "Cloudflare Worker",
                footer: workerSectionFooter,
                footerIsCritical: workerStatus.failureMessage != nil
            ) {
                workerURLRow

                uploadTokenRow

                if isWorkerOutdated, let deployed = deployedWorkerVersion, let latest = latestWorkerVersion {
                    InterfaceRow("Worker update available") {
                        InterfaceRowStatusText("v\(deployed) → v\(latest)")
                    }
                }
            }
        }
        .onAppear {
            loadFromStore()
            Task { focusedCredentialField = nil }
        }
        .onDisappear {
            cancelVerification()
        }
        .task {
            guard !UpshotStorage.isRenderingStates else { return }
            if isWorkerConfigured {
                startVerification()
            }
        }
    }

    private var uploadTokenRow: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            InterfaceRow("Upload Token") {
                Button(tokenRevealed ? "Hide" : "Show") {
                    tokenRevealed.toggle()
                }
                .disabled(uploadToken.isEmpty)
                .help(tokenRevealed ? "Hide token" : "Reveal token")

                Button(tokenCopied ? "Copied" : "Copy") {
                    copyToken()
                }
                .disabled(uploadToken.isEmpty)
                .motion(.morphQuick, value: tokenCopied)
            }

            Group {
                if tokenRevealed {
                    TextField("", text: $uploadToken, prompt: Text("Paste upload token"))
                } else {
                    SecureField("", text: $uploadToken, prompt: Text("Paste upload token"))
                }
            }
            .labelsHidden()
            .font(.dsBody)
            .lineLimit(1)
            .textContentType(.init(rawValue: ""))
            .autocorrectionDisabled(true)
            .interfaceFieldChrome()
            .focused($focusedCredentialField, equals: .uploadToken)
            .accessibilityLabel("Upload Token")
            .onChange(of: uploadToken) { tokenDidChange() }
        }
        .padding(.bottom, Space.xs)
    }

    private var workerURLRow: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            InterfaceRow("Worker URL") {
                SettingsConnectionStatusLabel(status: workerStatus, isConfigured: isWorkerConfigured)
                    .motion(.morphQuick, value: workerStatus)
                Button("Verify") {
                    startVerification()
                }
                .disabled(!isWorkerConfigured || workerStatus == .checking)
            }

            TextField("", text: $workerURL, prompt: Text("https://…workers.dev"))
                .labelsHidden()
                .font(.dsBody)
                .lineLimit(1)
                .multilineTextAlignment(.leading)
                .interfaceFieldChrome()
                .focused($focusedCredentialField, equals: .workerURL)
                .accessibilityLabel("Worker URL")
                .onChange(of: workerURL) { _, newValue in
                    let cleaned = newValue.components(separatedBy: .whitespacesAndNewlines).joined()
                    if cleaned != newValue {
                        workerURL = cleaned
                    }
                    workerURLDidChange()
                }
        }
        .padding(.bottom, Space.xs)
    }

    private func loadFromStore() {
        if UpshotStorage.isRenderingStates {
            let populated = StateRenderer.scenario.contains("configured")
                || StateRenderer.scenario.contains("connected")
                || StateRenderer.scenario.contains("failed")
                || StateRenderer.scenario.contains("update")
            workerURL = populated ? "https://uploads.example.com" : ""
            uploadToken = populated ? String(repeating: "0", count: 64) : ""
            workerStatus = StateRenderer.scenario.contains("connected") || StateRenderer.scenario.contains("update")
                ? .connected
                : StateRenderer.scenario.contains("failed")
                    ? .failed("Could not connect to the worker.")
                    : .unchecked
            if StateRenderer.scenario.contains("update") {
                deployedWorkerVersion = "1.2.0"
                latestWorkerVersion = "1.3.0"
            }
            isLoading = false
            return
        }
        isLoading = true
        workerURL = store.workerURL
        uploadToken = store.uploadToken

        DispatchQueue.main.async {
            isLoading = false
        }
    }

    private func copyToken() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(uploadToken, forType: .string)
        tokenCopied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            tokenCopied = false
        }
    }

    private func workerURLDidChange() {
        guard !UpshotStorage.isRenderingStates, !isLoading else { return }
        let normalized = workerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized != store.workerURL else { return }
        cancelVerification()
        workerStatus = .unchecked
        deployedWorkerVersion = nil
        store.workerURL = normalized
    }

    private func tokenDidChange() {
        guard !UpshotStorage.isRenderingStates, !isLoading else { return }
        let normalized = uploadToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized != store.uploadToken else { return }
        cancelVerification()
        deployedWorkerVersion = nil
        if store.setUploadToken(normalized) {
            workerStatus = .unchecked
        } else {
            workerStatus = .failed("Could not save the upload token to Keychain.")
        }
    }

    private func cancelVerification() {
        verificationTask?.cancel()
        verificationTask = nil
        verificationGeneration += 1
        if workerStatus == .checking {
            workerStatus = .unchecked
        }
    }

    private func startVerification() {
        let normalizedURL = workerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedToken = uploadToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalizedURL != store.workerURL {
            store.workerURL = normalizedURL
        }
        if normalizedToken != store.uploadToken, !store.setUploadToken(normalizedToken) {
            cancelVerification()
            workerStatus = .failed("Could not save the upload token to Keychain.")
            return
        }

        verificationTask?.cancel()
        verificationGeneration += 1
        let generation = verificationGeneration
        workerStatus = .checking

        verificationTask = Task {
            await testWorkerConnection(generation: generation, rawURL: normalizedURL, token: normalizedToken)
        }
    }

    private func isCurrentVerification(_ generation: Int, rawURL: String, token: String) -> Bool {
        !Task.isCancelled
            && verificationGeneration == generation
            && workerURL.trimmingCharacters(in: .whitespacesAndNewlines) == rawURL
            && uploadToken.trimmingCharacters(in: .whitespacesAndNewlines) == token
    }

    private func testWorkerConnection(generation: Int, rawURL: String, token: String) async {
        let raw = rawURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let base = raw.lowercased().hasPrefix("http") ? raw : "https://\(raw)"

        guard let setupURL = URL(string: "\(base)/api/setup"),
              let pingURL = URL(string: "\(base)/api/ping") else {
            guard isCurrentVerification(generation, rawURL: rawURL, token: token) else { return }
            workerStatus = .failed("Invalid URL")
            return
        }

        do {
            var request = URLRequest(url: setupURL)
            request.httpMethod = "POST"
            request.timeoutInterval = 15
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

            let (_, response) = try await URLSession.shared.data(for: request)
            guard isCurrentVerification(generation, rawURL: rawURL, token: token) else { return }
            if let http = response as? HTTPURLResponse {
                switch http.statusCode {
                case 200, 404:
                    break
                case 401, 403:
                    workerStatus = .failed("Invalid token")
                    return
                default:
                    workerStatus = .failed("Setup failed (HTTP \(http.statusCode))")
                    return
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentVerification(generation, rawURL: rawURL, token: token) else { return }
            workerStatus = .failed(error.localizedDescription)
            return
        }

        var request = URLRequest(url: pingURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard isCurrentVerification(generation, rawURL: rawURL, token: token) else { return }
            guard let http = response as? HTTPURLResponse else {
                workerStatus = .failed("No response")
                return
            }

            switch http.statusCode {
            case 200:
                guard let ping = Self.decodePing(from: data), ping.ok == true else {
                    workerStatus = .failed("Unexpected response from worker")
                    return
                }
                workerStatus = .connected
                deployedWorkerVersion = ping.version
                await fetchLatestWorkerInfo(generation: generation, rawURL: rawURL, token: token)
            case 401, 403:
                workerStatus = .failed("Invalid token")
            default:
                workerStatus = .failed("HTTP \(http.statusCode)")
            }
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentVerification(generation, rawURL: rawURL, token: token) else { return }
            workerStatus = .failed(error.localizedDescription)
        }
    }

    private func fetchLatestWorkerInfo(generation: Int, rawURL: String, token: String) async {
        guard let url = URL(string: Self.versionManifestURL) else { return }

        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard isCurrentVerification(generation, rawURL: rawURL, token: token) else { return }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
            let manifest = try JSONDecoder().decode(WorkerVersionManifest.self, from: data)
            latestWorkerVersion = manifest.version
        } catch {

        }
    }

    private struct PingResponse: Decodable {
        let ok: Bool?
        let version: String?
    }

    private static func decodePing(from data: Data) -> PingResponse? {
        try? JSONDecoder().decode(PingResponse.self, from: data)
    }

    private static func isVersion(_ lhs: String, olderThan rhs: String) -> Bool {
        func components(_ value: String) -> [Int] {
            value
                .split(separator: ".")
                .map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        }

        let a = components(lhs)
        let b = components(rhs)
        let count = max(a.count, b.count)
        for index in 0..<count {
            let left = index < a.count ? a[index] : 0
            let right = index < b.count ? b[index] : 0
            if left != right { return left < right }
        }
        return false
    }
}

private struct WorkerVersionManifest: Decodable {
    let version: String
}

private enum CredentialField: Hashable {
    case uploadToken
    case workerURL
}
