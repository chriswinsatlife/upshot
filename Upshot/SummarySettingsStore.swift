import Foundation

@Observable
final class SummarySettingsStore {
    static let shared = SummarySettingsStore()

    private enum Keys {
        static let provider = "summaryProvider"
        static let accountID = "summaryCloudflareAccountID"
        static let serverAddress = "summaryServerAddress"
        static let failure = "summaryLastFailure"
        static func model(_ provider: SummaryProvider) -> String { "summaryModel.\(provider.rawValue)" }
        static func apiKey(_ provider: SummaryProvider) -> String { "summary_api_key_\(provider.rawValue)" }
        static func verifiedFingerprint(_ provider: SummaryProvider) -> String { "summaryVerifiedFingerprint.\(provider.rawValue)" }
        static func cachedModels(_ provider: SummaryProvider) -> String { "summaryCachedModels.\(provider.rawValue)" }
    }

    private static let turnedOff = "off"

    private let defaults = UpshotStorage.defaults
    private var models: [SummaryProvider: String]
    private var apiKeys: [SummaryProvider: String]
    private var verifiedFingerprints: [SummaryProvider: String]
    private var cachedModelsByProvider: [SummaryProvider: [String]]

    var provider: SummaryProvider? {
        didSet {
            guard provider != oldValue else { return }
            defaults.set(provider?.rawValue ?? Self.turnedOff, forKey: Keys.provider)
            lastFailure = nil
            AppLog.event("settings", "summary_provider_changed", fields: ["provider": provider?.rawValue ?? Self.turnedOff])
        }
    }

    var accountID: String {
        didSet { defaults.set(accountID, forKey: Keys.accountID) }
    }

    var serverAddress: String {
        didSet { defaults.set(serverAddress, forKey: Keys.serverAddress) }
    }

    var lastFailure: String? {
        didSet { defaults.set(lastFailure, forKey: Keys.failure) }
    }

    private init() {
        let storedProvider = defaults.string(forKey: Keys.provider)
        provider = storedProvider == Self.turnedOff ? nil : storedProvider.flatMap(SummaryProvider.init(rawValue:)) ?? .openAI
        accountID = defaults.string(forKey: Keys.accountID) ?? ""
        serverAddress = defaults.string(forKey: Keys.serverAddress) ?? ""
        lastFailure = defaults.string(forKey: Keys.failure)
        models = [:]
        apiKeys = [:]
        verifiedFingerprints = [:]
        cachedModelsByProvider = [:]
        for provider in SummaryProvider.allCases {
            models[provider] = defaults.string(forKey: Keys.model(provider)) ?? provider.defaultModel
            if provider.acceptsAPIKey {
                apiKeys[provider] = KeychainPasswordStore.password(for: Keys.apiKey(provider)) ?? ""
            }
            if let fingerprint = defaults.string(forKey: Keys.verifiedFingerprint(provider)), !fingerprint.isEmpty {
                verifiedFingerprints[provider] = fingerprint
            }
            if let cached = defaults.stringArray(forKey: Keys.cachedModels(provider)), !cached.isEmpty {
                cachedModelsByProvider[provider] = cached
            }
        }
    }

    func model(for provider: SummaryProvider) -> String {
        models[provider] ?? ""
    }

    func setModel(_ model: String, for provider: SummaryProvider) {
        models[provider] = model
        defaults.set(model, forKey: Keys.model(provider))
    }

    func apiKey(for provider: SummaryProvider) -> String {
        apiKeys[provider] ?? ""
    }

    func setAPIKey(_ apiKey: String, for provider: SummaryProvider) {
        let previous = (apiKeys[provider] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        apiKeys[provider] = apiKey
        KeychainPasswordStore.setPassword(trimmed, for: Keys.apiKey(provider))
        if trimmed != previous {
            clearVerification(for: provider)
        }
    }

    func removeAPIKey(for provider: SummaryProvider) {
        apiKeys[provider] = ""
        KeychainPasswordStore.removePassword(for: Keys.apiKey(provider))
        clearVerification(for: provider)
    }

    func hasAPIKey(for provider: SummaryProvider) -> Bool {
        !apiKey(for: provider).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var providersWithSavedKeys: [SummaryProvider] {
        SummaryProvider.allCases.filter { $0.acceptsAPIKey && hasAPIKey(for: $0) }
    }

    func configuration(for provider: SummaryProvider) -> SummaryConfiguration {
        SummaryConfiguration(
            provider: provider,
            model: model(for: provider).trimmingCharacters(in: .whitespacesAndNewlines),
            apiKey: apiKey(for: provider).trimmingCharacters(in: .whitespacesAndNewlines),
            accountID: accountID.trimmingCharacters(in: .whitespacesAndNewlines),
            serverAddress: serverAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    var configuration: SummaryConfiguration? {
        guard let provider else { return nil }
        return configuration(for: provider)
    }

    func isVerified(for provider: SummaryProvider) -> Bool {
        let config = configuration(for: provider)
        guard !provider.requiresAPIKey || !config.apiKey.isEmpty else { return false }
        guard provider == .appleIntelligence || config.baseURL != nil else { return false }
        return verifiedFingerprints[provider] == config.credentialFingerprint
    }

    func markVerified(for configuration: SummaryConfiguration) {
        let fingerprint = configuration.credentialFingerprint
        verifiedFingerprints[configuration.provider] = fingerprint
        if !UpshotStorage.isRenderingStates {
            defaults.set(fingerprint, forKey: Keys.verifiedFingerprint(configuration.provider))
        }
    }

    func clearVerification(for provider: SummaryProvider) {
        verifiedFingerprints.removeValue(forKey: provider)
        if !UpshotStorage.isRenderingStates {
            defaults.removeObject(forKey: Keys.verifiedFingerprint(provider))
        }
    }

    func cachedModels(for provider: SummaryProvider) -> [String] {
        cachedModelsByProvider[provider] ?? []
    }

    func setCachedModels(_ names: [String], for provider: SummaryProvider) {
        cachedModelsByProvider[provider] = names
        if !UpshotStorage.isRenderingStates {
            if names.isEmpty {
                defaults.removeObject(forKey: Keys.cachedModels(provider))
            } else {
                defaults.set(names, forKey: Keys.cachedModels(provider))
            }
        }
    }

    func selectableModels(for provider: SummaryProvider) -> [String] {
        let fetched = cachedModels(for: provider)
        if !fetched.isEmpty {
            return fetched
        }
        return provider.curatedModels
    }

    func prepareRenderState(
        provider: SummaryProvider?,
        model: String? = nil,
        apiKey: String = "",
        accountID: String = "",
        serverAddress: String = "",
        verified: Bool = false,
        savedProviders: [SummaryProvider] = [],
        failure: String? = nil
    ) {
        assert(UpshotStorage.isRenderingStates)
        for item in SummaryProvider.allCases {
            apiKeys[item] = ""
            verifiedFingerprints.removeValue(forKey: item)
            cachedModelsByProvider.removeValue(forKey: item)
        }
        self.provider = provider
        self.accountID = accountID
        self.serverAddress = serverAddress
        for saved in savedProviders {
            apiKeys[saved] = String(repeating: "0", count: 48)
            markVerified(for: configuration(for: saved))
        }
        if let provider {
            setModel(model ?? provider.defaultModel, for: provider)
            apiKeys[provider] = apiKey
            if verified {
                markVerified(for: configuration(for: provider))
            } else {
                verifiedFingerprints.removeValue(forKey: provider)
            }
        }
        lastFailure = failure
    }
}
