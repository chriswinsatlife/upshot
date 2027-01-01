import SwiftUI

struct SettingsAIPane: View {
    @State private var store = SummarySettingsStore.shared
    @State private var transientStatusByProvider: [SummaryProvider: SettingsConnectionStatus] = [:]
    @State private var verificationTasks: [SummaryProvider: Task<Void, Never>] = [:]
    @State private var verificationGenerationByProvider: [SummaryProvider: Int] = [:]
    @State private var manualRefreshTask: Task<Void, Never>?
    @State private var modelRefreshGeneration = 0
    @State private var isRefreshingModels = false
    @State private var modelFetchError: String?
    @State private var keyRevealed = false
    @State private var usingCustomModelForProvider: Set<SummaryProvider> = []
    @FocusState private var focusedField: FocusedField?

    private enum FocusedField: Hashable {
        case apiKey(SummaryProvider, Bool)
        case customModel(SummaryProvider)
    }

    private enum ModelMenuSelection: Hashable {
        case empty
        case model(String)
        case custom
    }

    private struct ProviderCredentialKey: Equatable {
        let provider: SummaryProvider
        let fingerprint: String
    }

    private var activeCredentialKey: ProviderCredentialKey? {
        guard let configuration = store.configuration else { return nil }
        return ProviderCredentialKey(provider: configuration.provider, fingerprint: configuration.credentialFingerprint)
    }

    var body: some View {
        InterfaceFormPage {
            activeModelSection

            if let provider = store.provider, provider != .appleIntelligence {
                connectionSection(provider)
            }

            if !store.providersWithSavedKeys.isEmpty {
                savedProvidersSection
            }
        }
        .motion(value: store.provider)
        .onAppear(perform: handleAppear)
        .onDisappear(perform: cancelPendingTasks)
        .onChange(of: store.provider) { _, newProvider in
            providerDidChange(to: newProvider)
        }
        .onChange(of: activeCredentialKey) { oldValue, newValue in
            guard let oldValue, let newValue,
                  oldValue.provider == newValue.provider,
                  oldValue.fingerprint != newValue.fingerprint else { return }
            cancelVerification(for: newValue.provider)
            modelFetchError = nil
        }
        .task(id: store.configuration.flatMap { $0.canAutoListModels ? $0.modelListIdentity : nil }) {
            await loadModels(force: false)
        }
    }

    private var activeModelSection: some View {
        InterfaceSection(
            "Summaries & Chapters",
            footer: activeModelFooter,
            footerIsCritical: activeModelFooterIsCritical
        ) {
            InterfacePickerRow("Provider", selection: $store.provider) {
                Text("Off").tag(SummaryProvider?.none)
                Divider()
                ForEach(SummaryProvider.cloudProviders) { provider in
                    Text(provider.title).tag(Optional(provider))
                }
                Divider()
                ForEach(SummaryProvider.localProviders) { provider in
                    Text(provider.title).tag(Optional(provider))
                }
            }

            if let provider = store.provider, provider.usesModelName {
                modelPickerRow(provider)
                if showsCustomModelField(for: provider) {
                    customModelRow(provider)
                }
            }
        }
    }

    private func modelPickerRow(_ provider: SummaryProvider) -> some View {
        let menuModels = store.selectableModels(for: provider)
        let curatedSet = Set(provider.curatedModels)
        let recommended = menuModels.filter { curatedSet.contains($0) }
        let discovered = menuModels.filter { !curatedSet.contains($0) }
        let currentModel = store.model(for: provider).trimmingCharacters(in: .whitespacesAndNewlines)

        return InterfaceRow("Model") {
            if menuModels.isEmpty {
                Text("Custom")
                    .font(.dsBody)
                    .foregroundStyle(Palette.secondaryLabel)
            } else {
                Picker("Model", selection: modelMenuSelection(for: provider, menuModels: menuModels)) {
                    if currentModel.isEmpty, !usingCustomModelForProvider.contains(provider) {
                        Text("Select a model…").tag(ModelMenuSelection.empty)
                        Divider()
                    }
                    if !recommended.isEmpty {
                        ForEach(recommended, id: \.self) { name in
                            Text(name).tag(ModelMenuSelection.model(name))
                        }
                        if !discovered.isEmpty {
                            Divider()
                        }
                    }
                    ForEach(discovered, id: \.self) { name in
                        Text(name).tag(ModelMenuSelection.model(name))
                    }
                    Divider()
                    Text("Custom Model…").tag(ModelMenuSelection.custom)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: 260, alignment: .trailing)
                .accessibilityLabel("Model")
            }

            refreshModelsButton(for: provider)
        }
    }

    private func refreshModelsButton(for provider: SummaryProvider) -> some View {
        let config = store.configuration(for: provider)
        let canRefresh = config.canListModels && !isRefreshingModels && !(provider == .custom && store.customKeyOriginMismatch)
        return Button {
            manualRefreshTask?.cancel()
            manualRefreshTask = Task { await loadModels(force: true) }
        } label: {
            Group {
                if isRefreshingModels {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: IconSize.actionButton, weight: .semibold))
                }
            }
            .frame(width: 14, height: 14)
        }
        .buttonStyle(.interfaceAction)
        .disabled(!canRefresh)
        .help(canRefresh ? "Refresh models from \(provider.title)" : "Enter credentials to refresh models from \(provider.title)")
        .accessibilityLabel("Refresh models")
    }

    private func customModelRow(_ provider: SummaryProvider) -> some View {
        InterfaceRow("Model ID") {
            TextField("", text: customModelBinding(provider), prompt: Text(customModelPrompt(for: provider)))
                .labelsHidden()
                .font(.dsBody)
                .multilineTextAlignment(.leading)
                .interfaceFieldChrome()
                .frame(width: 260)
                .focused($focusedField, equals: .customModel(provider))
                .accessibilityLabel("Model ID")
        }
        .id("custom-model-\(provider.rawValue)")
    }

    private func connectionSection(_ provider: SummaryProvider) -> some View {
        let status = effectiveStatus(for: provider)
        let config = store.configuration(for: provider)
        let hasOriginMismatch = provider == .custom && store.customKeyOriginMismatch

        return InterfaceSection(
            provider.title,
            footer: connectionFooter(for: provider, status: status, config: config, hasOriginMismatch: hasOriginMismatch),
            footerIsCritical: status.failureMessage != nil || store.keychainSaveFailure != nil || hasOriginMismatch
        ) {
            if provider == .cloudflare {
                stackedFieldRow("Account ID", prompt: "Cloudflare account ID", text: $store.accountID)
            }

            if provider == .custom {
                stackedFieldRow("Server URL", prompt: "http://localhost:8000/v1", text: $store.serverAddress)
                if hasOriginMismatch {
                    InterfaceRow("Server changed") {
                        Button("Use Saved Key Here") {
                            store.authorizeCustomKeyForCurrentOrigin()
                        }
                        Button("Clear Key", role: .destructive) {
                            removeKey(for: .custom)
                        }
                    }
                }
            }

            if provider.acceptsAPIKey {
                apiKeyRow(provider, status: status, config: config, hasOriginMismatch: hasOriginMismatch)
            } else {
                localServerRow(provider, status: status, config: config)
            }
        }
        .id("connection-\(provider.rawValue)")
    }

    private func stackedFieldRow(_ title: String, prompt: String, text: Binding<String>) -> some View {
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

    private func apiKeyRow(
        _ provider: SummaryProvider,
        status: SettingsConnectionStatus,
        config: SummaryConfiguration,
        hasOriginMismatch: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            InterfaceRow("API Key") {
                SettingsConnectionStatusLabel(status: status, isConfigured: config.isComplete && !hasOriginMismatch)
                    .motion(.morphQuick, value: status)
                Button("Verify") { verify(provider) }
                    .disabled(!config.isComplete || status == .checking || hasOriginMismatch)
                Button(keyRevealed ? "Hide" : "Show") {
                    let wasFocused = focusedField == .apiKey(provider, keyRevealed)
                    keyRevealed.toggle()
                    if wasFocused {
                        let nextRevealed = keyRevealed
                        Task { @MainActor in
                            focusedField = .apiKey(provider, nextRevealed)
                        }
                    }
                }
                .disabled(store.apiKey(for: provider).isEmpty)
            }
            Group {
                if keyRevealed {
                    TextField("", text: apiKeyBinding(provider), prompt: apiKeyPrompt(provider))
                        .focused($focusedField, equals: .apiKey(provider, true))
                } else {
                    SecureField("", text: apiKeyBinding(provider), prompt: apiKeyPrompt(provider))
                        .focused($focusedField, equals: .apiKey(provider, false))
                }
            }
            .labelsHidden()
            .font(.dsBody)
            .lineLimit(1)
            .textContentType(.init(rawValue: ""))
            .autocorrectionDisabled(true)
            .interfaceFieldChrome()
            .accessibilityLabel("\(provider.title) API Key")
            .id("api-key-\(provider.rawValue)-\(keyRevealed)")
        }
        .padding(.bottom, Space.xs)
    }

    private func localServerRow(_ provider: SummaryProvider, status: SettingsConnectionStatus, config: SummaryConfiguration) -> some View {
        InterfaceRow("Server") {
            if let url = config.baseURL?.absoluteString {
                InterfaceRowStatusText(url)
            }
            SettingsConnectionStatusLabel(status: status, isConfigured: config.isComplete)
                .motion(.morphQuick, value: status)
            Button("Verify") { verify(provider) }
                .disabled(!config.isComplete || status == .checking)
        }
    }

    private var savedProvidersSection: some View {
        InterfaceSection("Saved API Keys") {
            ForEach(store.providersWithSavedKeys) { saved in
                savedProviderRow(saved)
            }
        }
    }

    private func savedProviderRow(_ saved: SummaryProvider) -> some View {
        let isActive = store.provider == saved
        let savedModel = store.model(for: saved).trimmingCharacters(in: .whitespacesAndNewlines)
        let isVerified = store.isVerified(for: saved)

        return HStack(alignment: .center, spacing: InterfaceMetrics.rowControlSpacing) {
            InterfaceRowLabel(saved.title, detail: savedModel.isEmpty ? nil : savedModel)
            Spacer(minLength: Space.l)
            if isVerified {
                HStack(spacing: Space.xs) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: IconSize.row))
                        .foregroundStyle(Palette.success)
                    Text("Connected")
                        .font(.dsBody)
                        .foregroundStyle(Palette.secondaryLabel)
                }
            } else {
                Text("Saved")
                    .font(.dsBody)
                    .foregroundStyle(Palette.secondaryLabel)
            }
            if isActive {
                Text("Active")
                    .font(.dsCaption)
                    .foregroundStyle(Palette.secondaryLabel)
                    .padding(.horizontal, Space.s)
                    .frame(height: InterfaceMetrics.controlHeight)
                    .background(Palette.fill, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            } else {
                Button("Use") {
                    store.provider = saved
                }
            }
            Button("Remove", role: .destructive) {
                removeKey(for: saved)
            }
        }
        .frame(minHeight: InterfaceMetrics.rowMinimumHeight)
    }

    private var activeModelFooter: String? {
        guard let provider = store.provider else {
            return "Shared recordings still include a transcript without AI summaries or chapters."
        }
        if provider == .appleIntelligence {
            return appleIntelligenceUnavailableReason ?? "Runs on-device with Apple Intelligence."
        }
        if let modelFetchError {
            return modelFetchError
        }
        if let lastFailure = store.lastFailure {
            return "The last summary was not written. \(lastFailure)"
        }
        return nil
    }

    private var activeModelFooterIsCritical: Bool {
        if store.provider == .appleIntelligence, appleIntelligenceUnavailableReason != nil {
            return true
        }
        return modelFetchError != nil || store.lastFailure != nil
    }

    private func connectionFooter(
        for provider: SummaryProvider,
        status: SettingsConnectionStatus,
        config: SummaryConfiguration,
        hasOriginMismatch: Bool
    ) -> String? {
        if let keychainFailure = store.keychainSaveFailure {
            return keychainFailure
        }
        if hasOriginMismatch {
            let destination = config.displayName
            return "The saved API key belongs to another server and is not sent to \(destination). Confirm reuse or clear the key."
        }
        if let failure = status.failureMessage {
            return failure
        }
        if let destination = config.remoteDestination {
            return "Sharing a recording sends the transcript to \(destination)."
        }
        return nil
    }

    private var appleIntelligenceUnavailableReason: String? {
        UpshotStorage.isRenderingStates ? nil : SummaryModelClient.appleIntelligenceUnavailableReason
    }

    private func effectiveStatus(for provider: SummaryProvider) -> SettingsConnectionStatus {
        if let transient = transientStatusByProvider[provider] {
            return transient
        }
        return store.isVerified(for: provider) ? .connected : .unchecked
    }

    private func showsCustomModelField(for provider: SummaryProvider) -> Bool {
        let menuModels = store.selectableModels(for: provider)
        if menuModels.isEmpty { return true }
        if usingCustomModelForProvider.contains(provider) { return true }
        let current = store.model(for: provider).trimmingCharacters(in: .whitespacesAndNewlines)
        return !current.isEmpty && !menuModels.contains(current)
    }

    private func modelMenuSelection(for provider: SummaryProvider, menuModels: [String]) -> Binding<ModelMenuSelection> {
        Binding(
            get: {
                if usingCustomModelForProvider.contains(provider) {
                    return .custom
                }
                let current = store.model(for: provider).trimmingCharacters(in: .whitespacesAndNewlines)
                if current.isEmpty {
                    return .empty
                }
                if menuModels.contains(current) {
                    return .model(current)
                }
                return .custom
            },
            set: { selection in
                switch selection {
                case .empty:
                    usingCustomModelForProvider.remove(provider)
                    cancelVerification(for: provider)
                    store.setModel("", for: provider)
                case .model(let name):
                    usingCustomModelForProvider.remove(provider)
                    if store.model(for: provider).trimmingCharacters(in: .whitespacesAndNewlines) != name {
                        cancelVerification(for: provider)
                    }
                    store.setModel(name, for: provider)
                    store.lastFailure = nil
                case .custom:
                    usingCustomModelForProvider.insert(provider)
                    Task { @MainActor in
                        focusedField = .customModel(provider)
                    }
                }
            }
        )
    }

    private func customModelPrompt(for provider: SummaryProvider) -> String {
        switch provider {
        case .ollama: "e.g. gemma4:latest"
        case .lmStudio, .custom: "Model identifier"
        default: provider.defaultModel.isEmpty ? "Model identifier" : "e.g. \(provider.defaultModel)"
        }
    }

    private func apiKeyPrompt(_ provider: SummaryProvider) -> Text {
        Text(provider.requiresAPIKey ? "Paste API key" : "Optional")
    }

    private func customModelBinding(_ provider: SummaryProvider) -> Binding<String> {
        Binding(
            get: { store.model(for: provider) },
            set: { newValue in
                let previous = store.model(for: provider).trimmingCharacters(in: .whitespacesAndNewlines)
                let next = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                usingCustomModelForProvider.insert(provider)
                if next != previous {
                    cancelVerification(for: provider)
                }
                store.setModel(newValue, for: provider)
                store.lastFailure = nil
            }
        )
    }

    private func apiKeyBinding(_ provider: SummaryProvider) -> Binding<String> {
        Binding(
            get: { store.apiKey(for: provider) },
            set: { newValue in
                let previous = store.apiKey(for: provider).trimmingCharacters(in: .whitespacesAndNewlines)
                let next = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                store.setAPIKey(newValue, for: provider)
                if next != previous {
                    cancelVerification(for: provider)
                    modelFetchError = nil
                    store.lastFailure = nil
                }
            }
        )
    }

    private func providerDidChange(to provider: SummaryProvider?) {
        keyRevealed = false
        modelFetchError = nil
        manualRefreshTask?.cancel()
        manualRefreshTask = nil
        modelRefreshGeneration += 1
        isRefreshingModels = false
        if let provider,
           store.model(for: provider).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !usingCustomModelForProvider.contains(provider),
           let first = store.selectableModels(for: provider).first {
            store.setModel(first, for: provider)
        }
    }

    private func cancelVerification(for provider: SummaryProvider) {
        verificationTasks[provider]?.cancel()
        verificationTasks.removeValue(forKey: provider)
        verificationGenerationByProvider[provider, default: 0] += 1
        transientStatusByProvider.removeValue(forKey: provider)
    }

    private func cancelPendingTasks() {
        for task in verificationTasks.values {
            task.cancel()
        }
        verificationTasks.removeAll()
        for provider in transientStatusByProvider.keys {
            if transientStatusByProvider[provider] == .checking {
                transientStatusByProvider.removeValue(forKey: provider)
            }
        }
        manualRefreshTask?.cancel()
        manualRefreshTask = nil
        modelRefreshGeneration += 1
        isRefreshingModels = false
    }

    private func verify(_ provider: SummaryProvider) {
        if provider == .custom && store.customKeyOriginMismatch { return }
        let configuration = store.configuration(for: provider)
        guard configuration.isComplete else { return }
        verificationTasks[provider]?.cancel()
        let generation = verificationGenerationByProvider[provider, default: 0] + 1
        verificationGenerationByProvider[provider] = generation
        transientStatusByProvider[provider] = .checking
        verificationTasks[provider] = Task {
            defer {
                if verificationGenerationByProvider[provider] == generation {
                    verificationTasks.removeValue(forKey: provider)
                    if transientStatusByProvider[provider] == .checking {
                        transientStatusByProvider.removeValue(forKey: provider)
                    }
                }
            }
            do {
                try await RecordingSummaryWriter.verify(configuration: configuration)
                try Task.checkCancellation()
                guard verificationGenerationByProvider[provider] == generation,
                      store.configuration(for: provider) == configuration else {
                    return
                }
                store.markVerified(for: configuration)
                transientStatusByProvider.removeValue(forKey: provider)
                if store.provider == provider {
                    store.lastFailure = nil
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled,
                      verificationGenerationByProvider[provider] == generation,
                      store.configuration(for: provider) == configuration else {
                    return
                }
                if case SummaryModelError.rejectedKey = error {
                    store.clearVerification(for: provider)
                }
                transientStatusByProvider[provider] = .failed(error.localizedDescription)
            }
            AppLog.event("settings", "summary_provider_verified", fields: [
                "provider": configuration.provider.rawValue,
                "connected": String(effectiveStatus(for: provider) == .connected)
            ])
        }
    }

    private func removeKey(for provider: SummaryProvider) {
        cancelVerification(for: provider)
        store.removeAPIKey(for: provider)
        if store.provider == provider {
            modelFetchError = nil
        }
    }

    private func loadModels(force: Bool) async {
        modelRefreshGeneration += 1
        let generation = modelRefreshGeneration
        modelFetchError = nil
        guard !UpshotStorage.isRenderingStates,
              let configuration = store.configuration,
              configuration.canListModels,
              (force || configuration.canAutoListModels),
              !(configuration.provider == .custom && store.customKeyOriginMismatch) else {
            isRefreshingModels = false
            return
        }
        isRefreshingModels = true
        defer {
            if generation == modelRefreshGeneration {
                isRefreshingModels = false
            }
        }
        do {
            if !force {
                try await Task.sleep(for: .milliseconds(350))
            }
            let names = try await SummaryModelClient.models(configuration: configuration)
            try Task.checkCancellation()
            guard generation == modelRefreshGeneration,
                  store.provider == configuration.provider,
                  store.configuration(for: configuration.provider).credentialFingerprint == configuration.credentialFingerprint else {
                return
            }
            if !names.isEmpty {
                store.setCachedModels(names, for: configuration)
                if store.model(for: configuration.provider).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   !usingCustomModelForProvider.contains(configuration.provider),
                   let first = names.first {
                    store.setModel(first, for: configuration.provider)
                }
            } else {
                store.clearCachedModels(for: configuration.provider)
                let suffix = configuration.provider.curatedModels.isEmpty ? "" : " Showing default models."
                modelFetchError = "\(configuration.displayName) returned no text models.\(suffix)"
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled,
                  generation == modelRefreshGeneration,
                  store.provider == configuration.provider,
                  store.configuration(for: configuration.provider).credentialFingerprint == configuration.credentialFingerprint else {
                return
            }
            let hasCached = store.cachedModels(for: configuration)?.isEmpty == false
            let suffix = hasCached
                ? " Showing previously loaded models."
                : (configuration.provider.curatedModels.isEmpty ? "" : " Showing default models.")
            modelFetchError = "Could not load models from \(configuration.displayName). \(error.localizedDescription)\(suffix)"
            AppLog.event("settings", "summary_models_not_listed", fields: [
                "provider": configuration.provider.rawValue,
                "error": AppLog.error(error)
            ])
        }
    }

    private func handleAppear() {
        guard UpshotStorage.isRenderingStates else { return }
        if let provider = store.provider {
            if StateRenderer.scenario.contains("connected") {
                transientStatusByProvider.removeValue(forKey: provider)
            } else if StateRenderer.scenario.contains("rejected") {
                transientStatusByProvider[provider] = .failed("\(provider.title) rejected the API key.")
            } else {
                transientStatusByProvider.removeValue(forKey: provider)
            }
        }
    }
}
