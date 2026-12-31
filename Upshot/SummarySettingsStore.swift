import Foundation

@Observable
final class SummarySettingsStore {
    static let shared = SummarySettingsStore()

    private enum Keys {
        static let provider = "summaryProvider"
        static let accountID = "summaryCloudflareAccountID"
        static let serverAddress = "summaryServerAddress"
        static let customKeyOrigin = "summaryCustomAPIKeyOrigin"
        static let failure = "summaryLastFailure"
        static func model(_ provider: SummaryProvider) -> String { "summaryModel.\(provider.rawValue)" }
        static func apiKey(_ provider: SummaryProvider) -> String { "summary_api_key_\(provider.rawValue)" }
        static func verifiedFingerprint(_ provider: SummaryProvider) -> String { "summaryVerifiedFingerprint.\(provider.rawValue)" }
        static func cachedModels(_ provider: SummaryProvider) -> String { "summaryCachedModels.\(provider.rawValue)" }
        static func cachedModelsFingerprint(_ provider: SummaryProvider) -> String { "summaryCachedModelsFingerprint.\(provider.rawValue)" }
    }

    private struct CachedModelCatalog {
        let fingerprint: String
        let models: [String]
    }

    private static let turnedOff = "off"

    private let defaults = UpshotStorage.defaults
    private var models: [SummaryProvider: String]
    private var apiKeys: [SummaryProvider: String]
    private var persistedNormalizedKeys: [SummaryProvider: String]
    private var verifiedFingerprints: [SummaryProvider: String]
    private var cachedModelsByProvider: [SummaryProvider: CachedModelCatalog]

    var provider: SummaryProvider? {
        didSet {
            guard provider != oldValue else { return }
            defaults.set(provider?.rawValue ?? Self.turnedOff, forKey: Keys.provider)
            lastFailure = nil
            AppLog.event("settings", "summary_provider_changed", fields: ["provider": provider?.rawValue ?? Self.turnedOff])
        }
    }

    var accountID: String {
        didSet {
            guard accountID != oldValue else { return }
            defaults.set(accountID, forKey: Keys.accountID)
        }
    }

    var serverAddress: String {
        didSet {
            guard serverAddress != oldValue else { return }
            defaults.set(serverAddress, forKey: Keys.serverAddress)
        }
    }

    private(set) var customAPIKeyOrigin: String? {
        didSet {
            guard customAPIKeyOrigin != oldValue else { return }
            if let customAPIKeyOrigin, !customAPIKeyOrigin.isEmpty {
                defaults.set(customAPIKeyOrigin, forKey: Keys.customKeyOrigin)
            } else {
                defaults.removeObject(forKey: Keys.customKeyOrigin)
            }
        }
    }

    var lastFailure: String? {
        didSet { defaults.set(lastFailure, forKey: Keys.failure) }
    }

    var keychainSaveFailure: String?

    private init() {
        let storedProvider = defaults.string(forKey: Keys.provider)
        provider = storedProvider == Self.turnedOff ? nil : storedProvider.flatMap(SummaryProvider.init(rawValue:)) ?? .openAI
        accountID = defaults.string(forKey: Keys.accountID) ?? ""
        serverAddress = defaults.string(forKey: Keys.serverAddress) ?? ""
        customAPIKeyOrigin = defaults.string(forKey: Keys.customKeyOrigin)
        lastFailure = defaults.string(forKey: Keys.failure)
        models = [:]
        apiKeys = [:]
        persistedNormalizedKeys = [:]
        verifiedFingerprints = [:]
        cachedModelsByProvider = [:]
        for provider in SummaryProvider.allCases {
            models[provider] = defaults.string(forKey: Keys.model(provider)) ?? provider.defaultModel
            if provider.acceptsAPIKey {
                let storedKey = KeychainPasswordStore.password(for: Keys.apiKey(provider)) ?? ""
                apiKeys[provider] = storedKey
                persistedNormalizedKeys[provider] = storedKey.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let fingerprint = defaults.string(forKey: Keys.verifiedFingerprint(provider)), !fingerprint.isEmpty {
                verifiedFingerprints[provider] = fingerprint
            }
            if let cached = defaults.stringArray(forKey: Keys.cachedModels(provider)),
               let fingerprint = defaults.string(forKey: Keys.cachedModelsFingerprint(provider)),
               !fingerprint.isEmpty {
                cachedModelsByProvider[provider] = CachedModelCatalog(fingerprint: fingerprint, models: cached)
            }
        }
        if customAPIKeyOrigin == nil, hasAPIKey(for: .custom) {
            customAPIKeyOrigin = currentCustomOrigin
        }
    }

    var currentCustomOrigin: String? {
        SummaryConfiguration(
            provider: .custom,
            model: "",
            apiKey: "",
            accountID: "",
            serverAddress: serverAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        ).normalizedServerOrigin
    }

    var customKeyOriginMismatch: Bool {
        guard hasAPIKey(for: .custom), let currentOrigin = currentCustomOrigin else { return false }
        guard let savedOrigin = customAPIKeyOrigin, !savedOrigin.isEmpty else { return false }
        return savedOrigin != currentOrigin
    }

    func authorizeCustomKeyForCurrentOrigin() {
        guard hasAPIKey(for: .custom), let currentOrigin = currentCustomOrigin else { return }
        customAPIKeyOrigin = currentOrigin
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
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let previousNormalized = persistedNormalizedKeys[provider] ?? ""
        apiKeys[provider] = apiKey
        guard trimmed != previousNormalized else { return }
        let saved = KeychainPasswordStore.setPassword(trimmed, for: Keys.apiKey(provider))
        guard saved else {
            keychainSaveFailure = "Could not save the \(provider.title) API key to Keychain."
            apiKeys[provider] = previousNormalized
            return
        }
        keychainSaveFailure = nil
        persistedNormalizedKeys[provider] = trimmed
        if provider == .custom {
            customAPIKeyOrigin = trimmed.isEmpty ? nil : currentCustomOrigin
        }
        clearVerification(for: provider)
    }

    func removeAPIKey(for provider: SummaryProvider) {
        let removed = KeychainPasswordStore.removePassword(for: Keys.apiKey(provider))
        guard removed else {
            keychainSaveFailure = "Could not remove the \(provider.title) API key from Keychain."
            return
        }
        keychainSaveFailure = nil
        apiKeys[provider] = ""
        persistedNormalizedKeys[provider] = ""
        if provider == .custom {
            customAPIKeyOrigin = nil
        }
        clearVerification(for: provider)
        clearCachedModels(for: provider)
    }

    func hasAPIKey(for provider: SummaryProvider) -> Bool {
        !(persistedNormalizedKeys[provider] ?? apiKey(for: provider).trimmingCharacters(in: .whitespacesAndNewlines)).isEmpty
    }

    var providersWithSavedKeys: [SummaryProvider] {
        SummaryProvider.allCases.filter { $0.acceptsAPIKey && hasAPIKey(for: $0) }
    }

    func configuration(for provider: SummaryProvider) -> SummaryConfiguration {
        let rawKey = apiKey(for: provider).trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveKey = (provider == .custom && customKeyOriginMismatch) ? "" : rawKey
        return SummaryConfiguration(
            provider: provider,
            model: model(for: provider).trimmingCharacters(in: .whitespacesAndNewlines),
            apiKey: effectiveKey,
            accountID: provider == .cloudflare ? accountID.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            serverAddress: provider == .custom ? serverAddress.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        )
    }

    var configuration: SummaryConfiguration? {
        guard let provider else { return nil }
        return configuration(for: provider)
    }

    func isVerified(for provider: SummaryProvider) -> Bool {
        if provider == .custom && customKeyOriginMismatch { return false }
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

    func cachedModels(for configuration: SummaryConfiguration) -> [String]? {
        guard let entry = cachedModelsByProvider[configuration.provider],
              entry.fingerprint == configuration.credentialFingerprint else {
            return nil
        }
        return entry.models
    }

    func setCachedModels(_ names: [String], for configuration: SummaryConfiguration) {
        let entry = CachedModelCatalog(fingerprint: configuration.credentialFingerprint, models: names)
        cachedModelsByProvider[configuration.provider] = entry
        if !UpshotStorage.isRenderingStates {
            defaults.set(names, forKey: Keys.cachedModels(configuration.provider))
            defaults.set(configuration.credentialFingerprint, forKey: Keys.cachedModelsFingerprint(configuration.provider))
        }
    }

    func clearCachedModels(for provider: SummaryProvider) {
        cachedModelsByProvider.removeValue(forKey: provider)
        if !UpshotStorage.isRenderingStates {
            defaults.removeObject(forKey: Keys.cachedModels(provider))
            defaults.removeObject(forKey: Keys.cachedModelsFingerprint(provider))
        }
    }

    func selectableModels(for provider: SummaryProvider) -> [String] {
        let config = configuration(for: provider)
        if let fetched = cachedModels(for: config) {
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
            persistedNormalizedKeys[item] = ""
            verifiedFingerprints.removeValue(forKey: item)
            cachedModelsByProvider.removeValue(forKey: item)
        }
        keychainSaveFailure = nil
        customAPIKeyOrigin = nil
        self.provider = provider
        self.accountID = accountID
        self.serverAddress = serverAddress
        for saved in savedProviders {
            let key = String(repeating: "0", count: 48)
            apiKeys[saved] = key
            persistedNormalizedKeys[saved] = key
            markVerified(for: configuration(for: saved))
        }
        if let provider {
            setModel(model ?? provider.defaultModel, for: provider)
            apiKeys[provider] = apiKey
            persistedNormalizedKeys[provider] = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if provider == .custom, !apiKey.isEmpty {
                customAPIKeyOrigin = currentCustomOrigin
            }
            if verified {
                markVerified(for: configuration(for: provider))
            } else {
                verifiedFingerprints.removeValue(forKey: provider)
            }
        }
        lastFailure = failure
    }
}
