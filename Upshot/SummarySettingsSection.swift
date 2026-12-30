import SwiftUI

struct SummarySettingsSection: View {
    @State private var store = SummarySettingsStore.shared
    @State private var status = SettingsConnectionStatus.unchecked
    @State private var verification: Task<Void, Never>?
    @State private var models: [String] = []
    @State private var keyRevealed = false
    @FocusState private var modelIsFocused: Bool

    private static let maximumSuggestions = 12

    var body: some View {
        InterfaceSection("Summaries", footer: footer, footerIsCritical: failure != nil) {
            InterfacePickerRow("Provider", selection: $store.provider) {
                Text("Off").tag(SummaryProvider?.none)
                Divider()
                ForEach(SummaryProvider.cloudProviders) { Text($0.title).tag(Optional($0)) }
                Divider()
                ForEach(SummaryProvider.localProviders) { Text($0.title).tag(Optional($0)) }
            }

            if let provider = store.provider {
                if provider == .cloudflare {
                    fieldRow("Account ID", prompt: "Cloudflare account ID", text: $store.accountID)
                }
                if provider == .custom {
                    fieldRow("Server", prompt: "http://localhost:8000/v1", text: $store.serverAddress)
                }
                if provider.usesModelName {
                    modelRow(provider)
                }
                if provider.acceptsAPIKey {
                    apiKeyRow(provider)
                }
            }
        }
        .motion(value: store.provider)
        .onAppear(perform: showRenderState)
        .onChange(of: store.configuration) { settingsDidChange() }
        .task(id: store.configuration.flatMap { $0.canListModels ? $0.modelListIdentity : nil }) { await loadModels() }
    }

    private var isConfigured: Bool { store.configuration?.isComplete == true }

    private var failure: String? {
        if store.provider == .appleIntelligence, let reason = appleIntelligenceUnavailableReason { return reason }
        return status.failureMessage ?? store.lastFailure.map { "The last summary was not written. \($0)" }
    }

    private var appleIntelligenceUnavailableReason: String? {
        UpshotStorage.isRenderingStates ? nil : SummaryModelClient.appleIntelligenceUnavailableReason
    }

    private var footer: String? {
        if let failure { return failure }
        return store.configuration?.remoteDestination.map { "Sharing a recording sends the transcript to \($0)." }
    }

    private func fieldRow(_ title: String, prompt: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            InterfaceRow(title) {}
            TextField("", text: text, prompt: Text(prompt))
                .labelsHidden()
                .font(.dsBody)
                .lineLimit(1)
                .interfaceFieldChrome()
                .accessibilityLabel(title)
        }
        .padding(.bottom, Space.xs)
    }

    private func modelRow(_ provider: SummaryProvider) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            InterfaceRow("Model") {
                if !provider.acceptsAPIKey { verificationControls }
            }
            TextField("", text: modelBinding(provider), prompt: Text("Model name"))
                .labelsHidden()
                .font(.dsBody)
                .lineLimit(1)
                .interfaceFieldChrome()
                .focused($modelIsFocused)
                .textInputSuggestions(modelIsFocused ? suggestions(provider) : [], id: \.self) { name in
                    Text(name).textInputCompletion(name)
                }
                .accessibilityLabel("Model")
        }
        .padding(.bottom, Space.xs)
    }

    private func apiKeyRow(_ provider: SummaryProvider) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            InterfaceRow("API Key") {
                verificationControls
                Button(keyRevealed ? "Hide" : "Show") { keyRevealed.toggle() }
                    .disabled(store.apiKey(for: provider).isEmpty)
            }
            Group {
                if keyRevealed {
                    TextField("", text: apiKeyBinding(provider), prompt: apiKeyPrompt(provider))
                } else {
                    SecureField("", text: apiKeyBinding(provider), prompt: apiKeyPrompt(provider))
                }
            }
            .labelsHidden()
            .font(.dsBody)
            .lineLimit(1)
            .interfaceFieldChrome()
            .accessibilityLabel("API Key")
        }
        .padding(.bottom, Space.xs)
    }

    @ViewBuilder
    private var verificationControls: some View {
        SettingsConnectionStatusLabel(status: status, isConfigured: isConfigured)
            .motion(.morphQuick, value: status)
        Button("Verify", action: verify)
            .disabled(!isConfigured || status == .checking)
    }

    private func apiKeyPrompt(_ provider: SummaryProvider) -> Text {
        Text(provider.requiresAPIKey ? "Paste the key" : "Optional")
    }

    private func modelBinding(_ provider: SummaryProvider) -> Binding<String> {
        Binding(get: { store.model(for: provider) }, set: { store.setModel($0, for: provider) })
    }

    private func apiKeyBinding(_ provider: SummaryProvider) -> Binding<String> {
        Binding(get: { store.apiKey(for: provider) }, set: { store.setAPIKey($0, for: provider) })
    }

    private func suggestions(_ provider: SummaryProvider) -> [String] {
        let typed = store.model(for: provider).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty, !models.contains(typed) else { return Array(models.prefix(Self.maximumSuggestions)) }
        return Array(models.filter { $0.localizedCaseInsensitiveContains(typed) }.prefix(Self.maximumSuggestions))
    }

    private func settingsDidChange() {
        guard !UpshotStorage.isRenderingStates else { return }
        verification?.cancel()
        status = .unchecked
        store.lastFailure = nil
    }

    private func verify() {
        guard let configuration = store.configuration else { return }
        verification?.cancel()
        status = .checking
        verification = Task {
            do {
                try await RecordingSummaryWriter.verify(configuration: configuration)
                try Task.checkCancellation()
                status = .connected
                store.lastFailure = nil
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                status = .failed(error.localizedDescription)
            }
            AppLog.event("settings", "summary_provider_verified", fields: [
                "provider": configuration.provider.rawValue, "connected": String(status == .connected)
            ])
        }
    }

    private func loadModels() async {
        models = []
        guard !UpshotStorage.isRenderingStates, let configuration = store.configuration, configuration.canListModels else { return }
        do {
            try await Task.sleep(for: .milliseconds(400))
            let names = try await SummaryModelClient.models(configuration: configuration)
            try Task.checkCancellation()
            models = names
            if store.model(for: configuration.provider).isEmpty, let first = names.first {
                store.setModel(first, for: configuration.provider)
            }
        } catch {
            guard !Task.isCancelled else { return }
            AppLog.event("settings", "summary_models_not_listed", fields: [
                "provider": configuration.provider.rawValue, "error": AppLog.error(error)
            ])
        }
    }

    private func showRenderState() {
        guard UpshotStorage.isRenderingStates else { return }
        status = StateRenderer.scenario.contains("connected") ? .connected : StateRenderer.scenario.contains("rejected") ? .failed("OpenAI rejected the API key.") : .unchecked
    }
}
