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
    }

    private static let turnedOff = "off"

    private let defaults = UpshotStorage.defaults
    private var models: [SummaryProvider: String]
    private var apiKeys: [SummaryProvider: String]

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
        for provider in SummaryProvider.allCases {
            models[provider] = defaults.string(forKey: Keys.model(provider)) ?? provider.defaultModel
            if provider.acceptsAPIKey {
                apiKeys[provider] = KeychainPasswordStore.password(for: Keys.apiKey(provider)) ?? ""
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
        apiKeys[provider] = apiKey
        KeychainPasswordStore.setPassword(
            apiKey.trimmingCharacters(in: .whitespacesAndNewlines), for: Keys.apiKey(provider)
        )
    }

    var configuration: SummaryConfiguration? {
        guard let provider else { return nil }
        return SummaryConfiguration(
            provider: provider,
            model: model(for: provider).trimmingCharacters(in: .whitespacesAndNewlines),
            apiKey: apiKey(for: provider).trimmingCharacters(in: .whitespacesAndNewlines),
            accountID: accountID.trimmingCharacters(in: .whitespacesAndNewlines),
            serverAddress: serverAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    func prepareRenderState(provider: SummaryProvider?, model: String? = nil, apiKey: String = "", accountID: String = "", serverAddress: String = "", failure: String? = nil) {
        assert(UpshotStorage.isRenderingStates)
        self.provider = provider
        if let provider {
            setModel(model ?? provider.defaultModel, for: provider)
            apiKeys[provider] = apiKey
        }
        self.accountID = accountID
        self.serverAddress = serverAddress
        lastFailure = failure
    }
}
