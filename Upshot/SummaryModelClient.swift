import Foundation
import FoundationModels

nonisolated enum SummaryModelError: LocalizedError, Equatable {
    case incompleteSettings
    case unreachable(String)
    case rejectedKey(String)
    case failed(String, String)
    case declined(String)
    case emptyAnswer(String)
    case appleIntelligenceUnavailable(String)
    case transcriptTooLong

    var errorDescription: String? {
        switch self {
        case .incompleteSettings: "The summary settings are incomplete."
        case .unreachable(let name): "\(name) did not respond."
        case .rejectedKey(let name): "\(name) rejected the API key."
        case .failed(let name, let reason): "\(name): \(reason)"
        case .declined(let name): "\(name) declined to summarize the transcript."
        case .emptyAnswer(let name): "\(name) returned no text."
        case .appleIntelligenceUnavailable(let reason): reason
        case .transcriptTooLong: "The transcript is too long for the model."
        }
    }
}

nonisolated enum SummaryModelClient {
    static let responseTimeout: TimeInterval = 600
    static let listTimeout: TimeInterval = 15
    static let anthropicVersion = "2026-10-21"
    static let anthropicMaximumOutputTokens = 16_000
    static let largestOllamaContext = 32_768
    static let unloadedLMStudioContext = 4_096

    @concurrent
    static func answer(instructions: String, input: String, configuration: SummaryConfiguration, contextWindow: Int? = nil) async throws -> String {
        guard configuration.isComplete else { throw SummaryModelError.incompleteSettings }
        let text = switch configuration.provider {
        case .appleIntelligence:
            try await appleIntelligenceAnswer(instructions: instructions, input: input)
        case .anthropic:
            try await anthropicAnswer(instructions: instructions, input: input, configuration: configuration)
        case .ollama:
            try await ollamaAnswer(instructions: instructions, input: input, configuration: configuration, contextWindow: contextWindow ?? largestOllamaContext)
        case .openAI, .google, .cloudflare, .vercel, .openRouter, .lmStudio, .custom:
            try await chatCompletionsAnswer(instructions: instructions, input: input, configuration: configuration)
        }
        let answer = removingReasoning(from: text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { throw SummaryModelError.emptyAnswer(configuration.displayName) }
        return answer
    }

    private static let maximumModelListPages = 20

    @concurrent
    static func models(configuration: SummaryConfiguration) async throws -> [String] {
        guard configuration.canListModels, let baseURL = configuration.baseURL else { return [] }
        switch configuration.provider {
        case .anthropic:
            return try await paginatedAnthropicModels(baseURL: baseURL, configuration: configuration)
        case .google:
            return try await paginatedGoogleModels(configuration: configuration)
        case .cloudflare:
            return try await paginatedCloudflareModels(baseURL: baseURL, configuration: configuration)
        case .ollama:
            let request = modelListRequest(baseURL.appending(path: "api/tags"), configuration)
            let data = try await send(request, configuration: configuration)
            return try parseModelNames(in: data, provider: .ollama, displayName: configuration.displayName)
        case .lmStudio:
            let nativeURL = baseURL.deletingLastPathComponent().appending(path: "api/v1/models")
            do {
                let data = try await send(modelListRequest(nativeURL, configuration), configuration: configuration)
                return try parseModelNames(
                    in: data,
                    provider: .lmStudio,
                    displayName: configuration.displayName,
                    isNativeLMStudio: true
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch SummaryModelError.failed(_, let reason) where reason == "The model list could not be read." {
                throw SummaryModelError.failed(configuration.displayName, reason)
            } catch {
                let request = modelListRequest(baseURL.appending(path: "models"), configuration)
                let data = try await send(request, configuration: configuration)
                return try parseModelNames(in: data, provider: .lmStudio, displayName: configuration.displayName)
            }
        default:
            let request = modelListRequest(baseURL.appending(path: "models"), configuration)
            let data = try await send(request, configuration: configuration)
            return try parseModelNames(in: data, provider: configuration.provider, displayName: configuration.displayName)
        }
    }

    @concurrent
    private static func paginatedAnthropicModels(baseURL: URL, configuration: SummaryConfiguration) async throws -> [String] {
        var collected: [[String: Any]] = []
        var afterID: String?
        var seenCursors: Set<String> = []
        for _ in 0..<maximumModelListPages {
            var queryItems = [URLQueryItem(name: "limit", value: "1000")]
            if let afterID {
                queryItems.append(URLQueryItem(name: "after_id", value: afterID))
            }
            let request = modelListRequest(baseURL.appending(path: "models").appending(queryItems: queryItems), configuration)
            let data = try await send(request, configuration: configuration)
            let object = try parseModelListEnvelope(data, displayName: configuration.displayName)
            let items = try extractModelListItems(from: object, displayName: configuration.displayName)
            collected.append(contentsOf: items)
            let hasMore = object["has_more"] as? Bool ?? false
            guard hasMore, let nextCursor = object["last_id"] as? String, !nextCursor.isEmpty, seenCursors.insert(nextCursor).inserted else {
                break
            }
            afterID = nextCursor
        }
        return try sortAndFilterModelItems(collected, provider: .anthropic, displayName: configuration.displayName)
    }

    @concurrent
    private static func paginatedGoogleModels(configuration: SummaryConfiguration) async throws -> [String] {
        var collected: [[String: Any]] = []
        var pageToken: String?
        var seenTokens: Set<String> = []
        for _ in 0..<maximumModelListPages {
            var components = URLComponents(string: "https://generativelanguage.googleapis.com/v1beta/models")!
            var queryItems = [URLQueryItem(name: "pageSize", value: "1000")]
            if let pageToken {
                queryItems.append(URLQueryItem(name: "pageToken", value: pageToken))
            }
            components.queryItems = queryItems
            let request = modelListRequest(components.url!, configuration)
            let data = try await send(request, configuration: configuration, useGoogleAPIKeyHeader: true)
            let object = try parseModelListEnvelope(data, displayName: configuration.displayName)
            let items = try extractModelListItems(from: object, displayName: configuration.displayName)
            collected.append(contentsOf: items)
            guard let nextToken = object["nextPageToken"] as? String, !nextToken.isEmpty, seenTokens.insert(nextToken).inserted else {
                break
            }
            pageToken = nextToken
        }
        return try sortAndFilterModelItems(collected, provider: .google, displayName: configuration.displayName)
    }

    @concurrent
    private static func paginatedCloudflareModels(baseURL: URL, configuration: SummaryConfiguration) async throws -> [String] {
        var collected: [[String: Any]] = []
        for page in 1...maximumModelListPages {
            var queryItems = [
                URLQueryItem(name: "task", value: "Text Generation"),
                URLQueryItem(name: "per_page", value: "1000"),
            ]
            if page > 1 {
                queryItems.append(URLQueryItem(name: "page", value: String(page)))
            }
            let request = modelListRequest(
                baseURL.deletingLastPathComponent().appending(path: "models/search").appending(queryItems: queryItems),
                configuration
            )
            let data = try await send(request, configuration: configuration)
            let object = try parseModelListEnvelope(data, displayName: configuration.displayName)
            let items = try extractModelListItems(from: object, displayName: configuration.displayName)
            collected.append(contentsOf: items)
            let resultInfo = object["result_info"] as? [String: Any]
            let totalPages = resultInfo?["total_pages"] as? Int ?? 1
            guard page < totalPages, !items.isEmpty else {
                break
            }
        }
        return try sortAndFilterModelItems(collected, provider: .cloudflare, displayName: configuration.displayName)
    }

    @concurrent
    static func contextWindow(configuration: SummaryConfiguration) async -> Int? {
        switch configuration.provider {
        case .appleIntelligence:
            return SystemLanguageModel.default.contextSize
        case .ollama:
            guard let baseURL = configuration.baseURL else { return nil }
            var request = URLRequest(url: baseURL.appending(path: "api/show"), timeoutInterval: listTimeout)
            request.httpMethod = "POST"
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["model": configuration.model])
            guard let data = try? await send(request, configuration: configuration),
                  let object = jsonObject(data) as? [String: Any],
                  let details = object["model_info"] as? [String: Any],
                  let length = details.first(where: { $0.key.hasSuffix(".context_length") })?.value as? Int else {
                return largestOllamaContext
            }
            return min(length, largestOllamaContext)
        case .lmStudio:
            guard let baseURL = configuration.baseURL else { return nil }
            let url = baseURL.deletingLastPathComponent().appending(path: "api/v1/models")
            guard let data = try? await send(modelListRequest(url, configuration), configuration: configuration),
                  let object = jsonObject(data) as? [String: Any],
                  let models = object["models"] as? [[String: Any]] else {
                return unloadedLMStudioContext
            }
            for model in models {
                let instances = model["loaded_instances"] as? [[String: Any]] ?? []
                guard model["key"] as? String == configuration.model || instances.contains(where: { $0["id"] as? String == configuration.model }) else { continue }
                let instance = instances.first { $0["id"] as? String == configuration.model } ?? instances.first
                return (instance?["config"] as? [String: Any])?["context_length"] as? Int ?? unloadedLMStudioContext
            }
            return unloadedLMStudioContext
        default:
            return nil
        }
    }

    static var appleIntelligenceUnavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.deviceNotEligible): "This Mac does not support Apple Intelligence."
        case .unavailable(.appleIntelligenceNotEnabled): "Apple Intelligence is turned off in System Settings."
        case .unavailable(.modelNotReady): "The Apple Intelligence model is still downloading."
        case .unavailable: "Apple Intelligence is unavailable."
        }
    }

    private static func chatCompletionsAnswer(instructions: String, input: String, configuration: SummaryConfiguration) async throws -> String {
        var body: [String: Any] = [
            "model": configuration.model,
            "messages": [["role": "system", "content": instructions], ["role": "user", "content": input]],
        ]
        if configuration.provider == .google, configuration.model == SummaryProvider.googleDefaultModel {
            body["reasoning_effort"] = "low"
        }
        let data = try await post("chat/completions", body: body, configuration: configuration)
        guard let object = jsonObject(data) as? [String: Any],
              let choice = (object["choices"] as? [[String: Any]])?.first,
              let message = choice["message"] as? [String: Any] else {
            throw SummaryModelError.failed(configuration.displayName, reason(in: data) ?? "The answer could not be read.")
        }
        if let text = message["content"] as? String { return text }
        let parts = message["content"] as? [[String: Any]] ?? []
        return parts.compactMap { $0["text"] as? String }.joined()
    }

    private static func anthropicAnswer(instructions: String, input: String, configuration: SummaryConfiguration) async throws -> String {
        let data = try await post("messages", body: [
            "model": configuration.model,
            "max_tokens": anthropicMaximumOutputTokens,
            "system": instructions,
            "messages": [["role": "user", "content": input]],
        ], configuration: configuration)
        guard let object = jsonObject(data) as? [String: Any], let content = object["content"] as? [[String: Any]] else {
            throw SummaryModelError.failed(configuration.displayName, "The answer could not be read.")
        }
        guard object["stop_reason"] as? String != "refusal" else {
            throw SummaryModelError.declined(configuration.displayName)
        }
        return content.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
    }

    private static func ollamaAnswer(instructions: String, input: String, configuration: SummaryConfiguration, contextWindow: Int) async throws -> String {
        let data = try await post("api/chat", body: [
            "model": configuration.model,
            "messages": [["role": "system", "content": instructions], ["role": "user", "content": input]],
            "stream": false,
            "options": ["num_ctx": contextWindow],
        ], configuration: configuration)
        guard let object = jsonObject(data) as? [String: Any],
              let text = (object["message"] as? [String: Any])?["content"] as? String else {
            throw SummaryModelError.failed(configuration.displayName, reason(in: data) ?? "The answer could not be read.")
        }
        return text
    }

    private static func appleIntelligenceAnswer(instructions: String, input: String) async throws -> String {
        if let reason = appleIntelligenceUnavailableReason { throw SummaryModelError.appleIntelligenceUnavailable(reason) }
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: instructions)
        return try await session.respond(to: input).content
    }

    private static func post(_ path: String, body: [String: Any], configuration: SummaryConfiguration) async throws -> Data {
        guard let baseURL = configuration.baseURL else { throw SummaryModelError.incompleteSettings }
        var request = URLRequest(url: baseURL.appending(path: path), timeoutInterval: responseTimeout)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await send(request, configuration: configuration)
    }

    private static func modelListRequest(_ url: URL, _ configuration: SummaryConfiguration) -> URLRequest {
        URLRequest(url: url, timeoutInterval: listTimeout)
    }

    private static func send(
        _ request: URLRequest,
        configuration: SummaryConfiguration,
        useGoogleAPIKeyHeader: Bool = false
    ) async throws -> Data {
        var request = request
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if configuration.provider == .anthropic {
            request.setValue(configuration.apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
        } else if useGoogleAPIKeyHeader, !configuration.apiKey.isEmpty {
            request.setValue(configuration.apiKey, forHTTPHeaderField: "x-goog-api-key")
        } else if !configuration.apiKey.isEmpty {
            request.setValue("Bearer \(configuration.apiKey)", forHTTPHeaderField: "Authorization")
        }
        let name = configuration.displayName
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            AppLog.event("recording", "summary_provider_unreachable", fields: [
                "provider": configuration.provider.rawValue, "error": AppLog.error(error)
            ])
            throw SummaryModelError.unreachable(name)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let reason = reason(in: data)
            if status == 401 || (status == 400 && Self.isExplicitAuthenticationRejection(data: data, reason: reason)) {
                throw SummaryModelError.rejectedKey(name)
            }
            throw SummaryModelError.failed(name, reason ?? "HTTP \(status)")
        }
        return data
    }

    private static func isExplicitAuthenticationRejection(data: Data, reason: String?) -> Bool {
        if hasStructuredKeyRejection(in: data) {
            return true
        }
        guard let reason else { return false }
        let lower = reason.lowercased()
        let nonAuthDenials = [
            "model",
            "permission",
            "quota",
            "billing",
            "credit",
            "rate limit",
            "rate-limit",
            "too many requests",
            "overloaded",
            "access",
            "region",
            "location",
            "tier",
        ]
        if nonAuthDenials.contains(where: { lower.contains($0) }) {
            return false
        }
        let authPhrases = [
            "api key not valid",
            "invalid api key",
            "please pass a valid api key",
            "incorrect api key",
            "invalid x-api-key",
            "missing api key",
            "api_key_invalid",
            "api key expired",
        ]
        return authPhrases.contains { lower.contains($0) }
    }

    private static func hasStructuredKeyRejection(in data: Data) -> Bool {
        let json = jsonObject(data)
        guard let object = json as? [String: Any] ?? (json as? [[String: Any]])?.first else { return false }
        let keyCodes = Set(["invalid_api_key", "api_key_invalid", "api_key_expired"])
        if let error = object["error"] as? [String: Any] {
            if let code = (error["code"] as? String)?.lowercased(), keyCodes.contains(code) {
                return true
            }
            if let details = error["details"] as? [[String: Any]] {
                for detail in details {
                    if let detailReason = (detail["reason"] as? String)?.lowercased(), keyCodes.contains(detailReason) {
                        return true
                    }
                }
            }
        }
        if let errors = object["errors"] as? [[String: Any]] {
            let cloudflareAuthCodes = Set([9106, 9109])
            for entry in errors {
                if let numericCode = entry["code"] as? Int, cloudflareAuthCodes.contains(numericCode) {
                    return true
                }
            }
        }
        return false
    }

    private static func jsonObject(_ data: Data) -> Any? {
        try? JSONSerialization.jsonObject(with: data)
    }

    static func reason(in data: Data) -> String? {
        let json = jsonObject(data)
        guard let object = json as? [String: Any] ?? (json as? [[String: Any]])?.first else { return nil }
        let candidates: [Any?] = [
            (object["error"] as? [String: Any])?["message"],
            object["error"],
            (object["errors"] as? [[String: Any]])?.first?["message"],
            object["message"],
            object["detail"],
        ]
        guard let text = candidates.lazy.compactMap({ $0 as? String }).first(where: { !$0.isEmpty }) else { return nil }
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return line.count > 200 ? String(line.prefix(199)) + "…" : line
    }

    private struct ParsedModel {
        let name: String
        let timestamp: Double
        let apiOrder: Int
    }

    static func modelNames(in data: Data, provider: SummaryProvider) -> [String] {
        (try? parseModelNames(in: data, provider: provider, displayName: provider.title)) ?? []
    }

    static func parseModelNames(
        in data: Data,
        provider: SummaryProvider,
        displayName: String,
        isNativeLMStudio: Bool = false
    ) throws -> [String] {
        let object = try parseModelListEnvelope(data, displayName: displayName)
        let items = try extractModelListItems(from: object, displayName: displayName)
        return try sortAndFilterModelItems(
            items,
            provider: provider,
            displayName: displayName,
            isNativeLMStudio: isNativeLMStudio
        )
    }

    private static func parseModelListEnvelope(_ data: Data, displayName: String) throws -> [String: Any] {
        guard let object = jsonObject(data) as? [String: Any] else {
            throw SummaryModelError.failed(displayName, "The model list could not be read.")
        }
        return object
    }

    private static func extractModelListItems(from object: [String: Any], displayName: String) throws -> [[String: Any]] {
        for key in ["data", "models", "result"] {
            if let items = object[key] as? [[String: Any]] {
                return items
            }
        }
        throw SummaryModelError.failed(displayName, "The model list could not be read.")
    }

    private static func sortAndFilterModelItems(
        _ items: [[String: Any]],
        provider: SummaryProvider,
        displayName: String = "",
        isNativeLMStudio: Bool = false
    ) throws -> [String] {
        var bestByName: [String: ParsedModel] = [:]
        var extractedIdentifierCount = 0

        for (index, item) in items.enumerated() {
            guard let name = extractedModelName(from: item, provider: provider) else {
                continue
            }
            extractedIdentifierCount += 1
            guard isSelectableModel(name, item: item, provider: provider, isNativeLMStudio: isNativeLMStudio) else {
                continue
            }
            let timestamp = extractedTimestamp(from: item)
            if let existing = bestByName[name] {
                if timestamp > existing.timestamp {
                    bestByName[name] = ParsedModel(name: name, timestamp: timestamp, apiOrder: existing.apiOrder)
                }
            } else {
                bestByName[name] = ParsedModel(name: name, timestamp: timestamp, apiOrder: index)
            }
        }

        if !items.isEmpty && extractedIdentifierCount == 0 {
            throw SummaryModelError.failed(displayName.isEmpty ? provider.title : displayName, "The model list could not be read.")
        }

        let curatedRank = Dictionary(uniqueKeysWithValues: provider.curatedModels.enumerated().map { ($0.element, $0.offset) })
        let sorted = bestByName.values.sorted { lhs, rhs in
            let lhsCurated = curatedRank[lhs.name]
            let rhsCurated = curatedRank[rhs.name]
            if let lhsCurated, let rhsCurated {
                return lhsCurated < rhsCurated
            }
            if lhsCurated != nil { return true }
            if rhsCurated != nil { return false }

            let lhsDated = isDatedSnapshot(lhs.name)
            let rhsDated = isDatedSnapshot(rhs.name)
            if lhsDated != rhsDated {
                return !lhsDated
            }

            if provider == .google {
                let lhsScore = geminiVersionScore(lhs.name)
                let rhsScore = geminiVersionScore(rhs.name)
                if lhsScore != rhsScore {
                    return lhsScore > rhsScore
                }
            }

            if lhs.timestamp != rhs.timestamp {
                return lhs.timestamp > rhs.timestamp
            }

            if provider == .anthropic {
                return lhs.apiOrder < rhs.apiOrder
            }

            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }

        return sorted.map(\.name)
    }

    private static func extractedModelName(from item: [String: Any], provider: SummaryProvider) -> String? {
        let raw: String? = switch provider {
        case .cloudflare:
            item["name"] as? String
        case .lmStudio:
            (item["key"] ?? item["id"] ?? item["name"]) as? String
        default:
            (item["id"] ?? item["name"] ?? item["model"]) as? String
        }
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized: String
        if provider == .google, trimmed.hasPrefix("models/") {
            normalized = String(trimmed.dropFirst("models/".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            normalized = trimmed
        }
        guard !normalized.isEmpty else { return nil }
        return normalized
    }

    private static func isSelectableModel(
        _ name: String,
        item: [String: Any],
        provider: SummaryProvider,
        isNativeLMStudio: Bool = false
    ) -> Bool {
        if (provider == .openAI || provider == .custom), isFineTunedModel(name) {
            return false
        }
        if provider == .vercel, let type = item["type"] as? String, type != "language" {
            return false
        }
        if provider == .lmStudio {
            if let type = item["type"] as? String {
                if type != "llm" && type != "vlm" {
                    return false
                }
            } else if isNativeLMStudio {
                return false
            }
        }
        if provider == .google,
           let methods = item["supportedGenerationMethods"] as? [String],
           !methods.contains("generateContent") {
            return false
        }
        if provider == .openRouter,
           let architecture = item["architecture"] as? [String: Any] {
            if let outputs = architecture["output_modalities"] as? [String], !outputs.contains("text") {
                return false
            }
            if let inputs = architecture["input_modalities"] as? [String], !inputs.contains("text") {
                return false
            }
        }
        return writesText(name)
    }

    private static func isFineTunedModel(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasPrefix("ft:") || lower.contains(":ft-")
    }

    private static func extractedTimestamp(from item: [String: Any]) -> Double {
        for key in ["released", "created"] {
            if let number = item[key] as? NSNumber {
                return number.doubleValue
            }
        }
        for key in ["created_at", "modified_at"] {
            if let text = item[key] as? String, let date = parseISO8601Date(text) {
                return date.timeIntervalSince1970
            }
        }
        return 0
    }

    private static func parseISO8601Date(_ text: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: text) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: text)
    }

    private static func isDatedSnapshot(_ name: String) -> Bool {
        name.range(of: #"-(20\d{2}-\d{2}-\d{2}|20\d{6}|\d{4})$"#, options: .regularExpression) != nil
    }

    private static func geminiVersionScore(_ name: String) -> Double {
        guard let range = name.range(of: #"gemini-(\d+)(?:\.(\d+))?"#, options: [.regularExpression, .caseInsensitive]) else {
            return 0
        }
        let matched = String(name[range]).dropFirst("gemini-".count)
        let parts = matched.split(separator: ".")
        let major = Double(parts.first ?? "") ?? 0
        let minor = parts.count > 1 ? (Double(parts[1]) ?? 0) : 0
        return major * 100 + minor
    }

    private static let excludedNameParts = [
        "embed", "whisper", "tts", "transcribe", "realtime", "audio", "image", "dall-e", "moderation",
        "babbage", "davinci", "text-curie", "text-ada", "sora", "veo", "imagen", "lyria", "rerank", "guard", "aqa",
        "robotics", "computer-use", "-live", "batch", "decision", "deep-research", "search-api", "codex",
        "banana", "antigravity", "genie", "turbo-instruct", "-healthcare", "code-davinci", "code-cushman",
        "text-similarity", "text-search",
    ]

    private static func writesText(_ name: String) -> Bool {
        !excludedNameParts.contains { name.localizedCaseInsensitiveContains($0) }
    }

    static func removingReasoning(from text: String) -> String {
        var remaining = text
        while let start = remaining.range(of: "<think>") {
            guard let end = remaining.range(of: "</think>", range: start.upperBound..<remaining.endIndex) else {
                remaining.removeSubrange(start.lowerBound..<remaining.endIndex)
                break
            }
            remaining.removeSubrange(start.lowerBound..<end.upperBound)
        }
        if let end = remaining.range(of: "</think>") {
            remaining.removeSubrange(remaining.startIndex..<end.upperBound)
        }
        return remaining
    }
}
