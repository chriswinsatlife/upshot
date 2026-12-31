import CryptoKit
import Foundation

nonisolated enum SummaryProvider: String, CaseIterable, Identifiable, Sendable {
    case openAI
    case anthropic
    case google
    case cloudflare
    case vercel
    case openRouter
    case appleIntelligence
    case ollama
    case lmStudio
    case custom

    static let cloudProviders: [Self] = [.openAI, .anthropic, .google, .cloudflare, .vercel, .openRouter]
    static let localProviders: [Self] = [.appleIntelligence, .ollama, .lmStudio, .custom]

    var id: Self { self }

    var title: String {
        switch self {
        case .openAI: "OpenAI"
        case .anthropic: "Anthropic"
        case .google: "Google"
        case .cloudflare: "Cloudflare"
        case .vercel: "Vercel"
        case .openRouter: "OpenRouter"
        case .appleIntelligence: "Apple Intelligence"
        case .ollama: "Ollama"
        case .lmStudio: "LM Studio"
        case .custom: "Custom"
        }
    }

    var defaultModel: String {
        switch self {
        case .openAI: "gpt-6-luna"
        case .anthropic: "claude-haiku-5-5"
        case .google: Self.googleDefaultModel
        case .cloudflare: "@cf/openai/gpt-oss-120b"
        case .vercel, .openRouter: "openai/gpt-6-luna"
        case .appleIntelligence, .ollama, .lmStudio, .custom: ""
        }
    }

    var curatedModels: [String] {
        switch self {
        case .openAI:
            [
                "gpt-6-luna",
                "gpt-6.1-terra",
                "gpt-6.1-sol",
                "gpt-6.3-astra",
                "gpt-6.2-astra",
                "gpt-6-sol",
                "gpt-6-astra",
                "gpt-4.1-mini",
                "gpt-4.1",
            ]
        case .anthropic:
            [
                "claude-haiku-5-5",
                "claude-sonnet-5-5",
                "claude-opus-5-5",
                "claude-sonnet-5-6",
                "claude-opus-5-6",
                "claude-fable-5-2",
            ]
        case .google:
            [
                "gemini-3.8-flash",
                "gemini-flash-latest",
                "gemini-3.5-flash-lite",
                "gemini-helium",
                "gemini-4-neon",
                "gemini-3.7-flash",
            ]
        case .cloudflare:
            [
                "@cf/openai/gpt-oss-120b",
                "@cf/meta/llama-4-scout-17b-16e-instruct",
                "@cf/meta/llama-3.3-70b-instruct-fp8-fast",
                "@cf/qwen/qwq-32b",
            ]
        case .vercel:
            [
                "openai/gpt-6-luna",
                "openai/gpt-6.1-terra",
                "google/gemini-3.8-flash",
                "anthropic/claude-haiku-5.5",
                "anthropic/claude-sonnet-5.5",
            ]
        case .openRouter:
            [
                "openai/gpt-6-luna",
                "google/gemini-3.8-flash",
                "anthropic/claude-haiku-5.5",
                "openai/gpt-6.1-terra",
                "anthropic/claude-sonnet-5.5",
            ]
        case .appleIntelligence, .ollama, .lmStudio, .custom:
            []
        }
    }

    static let googleDefaultModel = "gemini-3.8-flash"

    var isCloudProvider: Bool { Self.cloudProviders.contains(self) }
    var requiresAPIKey: Bool { isCloudProvider }
    var acceptsAPIKey: Bool { isCloudProvider || self == .custom }
    var usesModelName: Bool { self != .appleIntelligence }
    var listsModelsWithoutAPIKey: Bool {
        switch self {
        case .vercel, .openRouter, .ollama, .lmStudio, .custom: true
        case .openAI, .anthropic, .google, .cloudflare, .appleIntelligence: false
        }
    }
}

nonisolated struct SummaryConfiguration: Equatable, Sendable {
    let provider: SummaryProvider
    let model: String
    let apiKey: String
    let accountID: String
    let serverAddress: String

    var isComplete: Bool {
        guard !provider.usesModelName || !model.isEmpty else { return false }
        guard !provider.requiresAPIKey || !apiKey.isEmpty else { return false }
        return provider == .appleIntelligence || baseURL != nil
    }

    var canListModels: Bool {
        provider.usesModelName && baseURL != nil && (provider.listsModelsWithoutAPIKey || !apiKey.isEmpty)
    }

    var canAutoListModels: Bool {
        canListModels && provider != .custom
    }

    var displayName: String {
        provider == .custom ? baseURL?.host() ?? provider.title : provider.title
    }

    var remoteDestination: String? {
        if provider.isCloudProvider { return provider.title }
        guard provider == .custom, let address = baseURL?.host(), !["localhost", "127.0.0.1", "::1"].contains(address) else { return nil }
        return address
    }

    var modelListIdentity: String {
        credentialFingerprint
    }

    var normalizedServerOrigin: String? {
        guard let baseURL, let scheme = baseURL.scheme?.lowercased(), let host = baseURL.host()?.lowercased() else {
            return nil
        }
        if let port = baseURL.port {
            return "\(scheme)://\(host):\(port)"
        }
        return "\(scheme)://\(host)"
    }

    var credentialFingerprint: String {
        let scopedAccount = provider == .cloudflare ? accountID : ""
        let scopedBaseURL = baseURL?.absoluteString ?? ""
        let material = [provider.rawValue, apiKey, scopedAccount, scopedBaseURL].joined(separator: "\n")
        let digest = SHA256.hash(data: Data(material.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    var baseURL: URL? {
        switch provider {
        case .openAI: URL(string: "https://api.openai.com/v1")
        case .anthropic: URL(string: "https://api.anthropic.com/v1")
        case .google: URL(string: "https://generativelanguage.googleapis.com/v1beta/openai")
        case .cloudflare: Self.cloudflareBaseURL(accountID: accountID)
        case .vercel: URL(string: "https://ai-gateway.vercel.sh/v1")
        case .openRouter: URL(string: "https://openrouter.ai/api/v1")
        case .appleIntelligence: nil
        case .ollama: URL(string: "http://localhost:11434")
        case .lmStudio: URL(string: "http://localhost:1234/v1")
        case .custom: Self.customBaseURL(serverAddress)
        }
    }

    private static func cloudflareBaseURL(accountID: String) -> URL? {
        guard !accountID.isEmpty, accountID.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return URL(string: "https://api.cloudflare.com/client/v4/accounts/\(accountID)/ai/v1")
    }

    static func customBaseURL(_ address: String) -> URL? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }
        let absolute = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
        guard var components = URLComponents(string: absolute),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              components.host?.isEmpty == false else { return nil }
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix("/chat/completions") { path.removeLast("/chat/completions".count) }
        while path.hasSuffix("/") { path.removeLast() }
        components.path = path.isEmpty ? "/v1" : path
        components.query = nil
        components.fragment = nil
        return components.url
    }
}
