import Foundation
import Synchronization

nonisolated final class ScriptedServer: URLProtocol, @unchecked Sendable {
    struct Exchange: Sendable {
        let url: String
        let method: String
        let headers: [String: String]
        let body: Data
        var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:] }
    }

    static let replies = Mutex<[(status: Int, body: String)]>([])
    static let exchanges = Mutex<[Exchange]>([])

    static func expect(_ status: Int, _ body: String) { replies.withLock { $0.append((status, body)) } }
    static func takeExchanges() -> [Exchange] {
        exchanges.withLock { let taken = $0; $0 = []; return taken }
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        var body = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { body.append(contentsOf: buffer[..<count]) }
            stream.close()
        }
        Self.exchanges.withLock {
            $0.append(Exchange(url: request.url!.absoluteString, method: request.httpMethod ?? "GET", headers: request.allHTTPHeaderFields ?? [:], body: body))
        }
        let reply = Self.replies.withLock { $0.isEmpty ? (status: 599, body: "{}") : $0.removeFirst() }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main
struct SummaryProviderChecks {
    static func configuration(_ provider: SummaryProvider, model: String? = nil, key: String = "test-key", account: String = "0a1b2c", server: String = "192.168.1.20:8000") -> SummaryConfiguration {
        SummaryConfiguration(provider: provider, model: model ?? (provider.defaultModel.isEmpty ? "local-model" : provider.defaultModel), apiKey: key, accountID: account, serverAddress: server)
    }

    static func check(_ condition: Bool, _ message: String) {
        guard !condition else { return }
        print("FAILED \(message)")
        exit(1)
    }

    static func failure(_ work: () async throws -> Void) async -> String {
        do { try await work(); return "no error" } catch { return error.localizedDescription }
    }

    static func checkRequests() async throws {
        let chatReply = #"{"choices":[{"message":{"role":"assistant","content":"<think>plan</think> A short summary. "}}]}"#
        let addresses: [(SummaryProvider, String)] = [
            (.openAI, "https://api.openai.com/v1/chat/completions"),
            (.google, "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"),
            (.cloudflare, "https://api.cloudflare.com/client/v4/accounts/0a1b2c/ai/v1/chat/completions"),
            (.vercel, "https://ai-gateway.vercel.sh/v1/chat/completions"),
            (.openRouter, "https://openrouter.ai/api/v1/chat/completions"),
            (.lmStudio, "http://localhost:1234/v1/chat/completions"),
            (.custom, "http://192.168.1.20:8000/v1/chat/completions"),
        ]
        for (provider, address) in addresses {
            ScriptedServer.expect(200, chatReply)
            let answer = try await SummaryModelClient.answer(instructions: "Summarize", input: "Spoken words", configuration: configuration(provider))
            check(answer == "A short summary.", "\(provider) answer: \(answer)")
            let exchange = ScriptedServer.takeExchanges()[0]
            check(exchange.url == address && exchange.method == "POST", "\(provider) address: \(exchange.url)")
            check(exchange.headers["Authorization"] == "Bearer test-key", "\(provider) key header")
            let messages = exchange.json["messages"] as? [[String: String]] ?? []
            check(messages.map { $0["role"] } == ["system", "user"] && messages.last?["content"] == "Spoken words", "\(provider) messages")
        }

        ScriptedServer.expect(200, #"{"content":[{"type":"thinking","thinking":""},{"type":"text","text":"From Claude."}],"stop_reason":"end_turn"}"#)
        check(try await SummaryModelClient.answer(instructions: "Summarize", input: "Spoken words", configuration: configuration(.anthropic)) == "From Claude.", "Anthropic answer")
        let anthropic = ScriptedServer.takeExchanges()[0]
        check(anthropic.url == "https://api.anthropic.com/v1/messages", "Anthropic address")
        check(anthropic.headers["x-api-key"] == "test-key" && anthropic.headers["anthropic-version"] == "2026-10-21" && anthropic.headers["Authorization"] == nil, "Anthropic headers")
        check(anthropic.json["system"] as? String == "Summarize" && anthropic.json["max_tokens"] as? Int == 16_000 && anthropic.json["temperature"] == nil, "Anthropic body")

        ScriptedServer.expect(200, #"{"content":[],"stop_reason":"refusal"}"#)
        check(await failure { _ = try await SummaryModelClient.answer(instructions: "", input: "x", configuration: configuration(.anthropic)) } == "Anthropic declined to summarize the transcript.", "Anthropic refusal")

        ScriptedServer.expect(200, #"{"message":{"role":"assistant","content":"From Ollama."},"done":true}"#)
        check(try await SummaryModelClient.answer(instructions: "Summarize", input: "Spoken words", configuration: configuration(.ollama, key: ""), contextWindow: 8_192) == "From Ollama.", "Ollama answer")
        let ollama = ScriptedServer.takeExchanges().last!
        check(ollama.url == "http://localhost:11434/api/chat" && ollama.headers["Authorization"] == nil, "Ollama address")
        check((ollama.json["options"] as? [String: Int])?["num_ctx"] == 8_192, "Ollama context length")
    }

    static func checkFailures() async {
        let replies: [(SummaryProvider, Int, String, String)] = [
            (.openAI, 401, #"{"error":{"message":"Incorrect API key provided"}}"#, "OpenAI rejected the API key."),
            (.google, 400, #"[{"error":{"code":400,"message":"Please pass a valid API key","status":"INVALID_ARGUMENT"}}]"#, "Google rejected the API key."),
            (.cloudflare, 400, #"{"success":false,"errors":[{"code":9106,"message":"Authentication failed (status: 400)"}]}"#, "Cloudflare rejected the API key."),
            (.openRouter, 402, #"{"error":{"message":"Insufficient credits"}}"#, "OpenRouter: Insufficient credits"),
            (.lmStudio, 400, #"{"error":"The model is not loaded"}"#, "LM Studio: The model is not loaded"),
            (.custom, 500, "gateway", "192.168.1.20: HTTP 500"),
            (.vercel, 200, #"{"choices":[{"message":{"content":""}}]}"#, "Vercel returned no text."),
        ]
        for (provider, status, body, message) in replies {
            ScriptedServer.expect(status, body)
            let text = await failure { _ = try await SummaryModelClient.answer(instructions: "", input: "x", configuration: configuration(provider)) }
            check(text == message, "\(provider) failure: \(text)")
        }
        _ = ScriptedServer.takeExchanges()
    }

    static func checkModelLists() async throws {
        let lists: [(SummaryProvider, String, String, [String])] = [
            (.openAI, "https://api.openai.com/v1/models", #"{"data":[{"id":"gpt-6-luna"},{"id":"text-embedding-3-small"},{"id":"gpt-live-1.2"},{"id":"gpt-4.1"}]}"#, ["gpt-4.1", "gpt-6-luna"]),
            (.anthropic, "https://api.anthropic.com/v1/models?limit=1000", #"{"data":[{"type":"model","id":"claude-opus-5-6"}]}"#, ["claude-opus-5-6"]),
            (.google, "https://generativelanguage.googleapis.com/v1beta/openai/models", #"{"data":[{"id":"models/gemini-3.8-flash"},{"id":"models/gemini-2.5-flash-preview-tts"}]}"#, ["gemini-3.8-flash"]),
            (.cloudflare, "https://api.cloudflare.com/client/v4/accounts/0a1b2c/ai/models/search?task=Text%20Generation&per_page=1000", #"{"result":[{"id":"fd81","name":"@cf/openai/gpt-oss-120b"}]}"#, ["@cf/openai/gpt-oss-120b", "openai/gpt-6-luna"]),
            (.vercel, "https://ai-gateway.vercel.sh/v1/models", #"{"data":[{"id":"openai/gpt-6-luna","type":"language"},{"id":"openai/clip","type":"video"},{"id":"meta/muse-ember","type":"language"}]}"#, ["openai/gpt-6-luna"]),
            (.openRouter, "https://openrouter.ai/api/v1/models", #"{"data":[{"id":"openai/gpt-6-luna","architecture":{"output_modalities":["text"]}},{"id":"a/draws","architecture":{"output_modalities":["image"]}}]}"#, ["openai/gpt-6-luna"]),
            (.ollama, "http://localhost:11434/api/tags", #"{"models":[{"name":"gemma4:latest"},{"name":"nomic-embed-text:latest"}]}"#, ["gemma4:latest"]),
            (.lmStudio, "http://localhost:1234/v1/models", #"{"data":[{"id":"qwen4-35b"}]}"#, ["qwen4-35b"]),
        ]
        for (provider, address, body, names) in lists {
            ScriptedServer.expect(200, body)
            let listed = try await SummaryModelClient.models(configuration: configuration(provider))
            check(listed == names, "\(provider) models: \(listed)")
            check(ScriptedServer.takeExchanges().first?.url == address, "\(provider) model list address")
        }
    }

    static func checkLongTranscripts() async throws {
        let sentence = "The next step opens the settings window and changes one option. "
        let transcript = String(repeating: sentence, count: 400)
        for limit in [500, 1_000, 7_788] {
            let segments = RecordingSummaryWriter.segments(of: transcript, limit: limit)
            check(segments.joined() == transcript, "Segments lose text at \(limit)")
            check(segments.allSatisfy { $0.count <= limit && !$0.isEmpty }, "Segment longer than \(limit)")
        }
        let unbroken = String(repeating: "あ", count: 2_501)
        check(RecordingSummaryWriter.segments(of: unbroken, limit: 1_000).joined() == unbroken, "Unbroken text")

        ScriptedServer.expect(200, #"{"model_info":{"gemma4.context_length":4096}}"#)
        let segmentCount = RecordingSummaryWriter.segments(of: transcript, limit: (4_096 - 1_500) * 3).count
        for index in 0..<segmentCount { ScriptedServer.expect(200, #"{"message":{"content":"Notes \#(index)"}}"#) }
        ScriptedServer.expect(200, #"{"message":{"content":"Combined."}}"#)
        let summary = try await RecordingSummaryWriter.summary(of: transcript, configuration: configuration(.ollama, key: ""))
        let sent = ScriptedServer.takeExchanges().dropFirst().map { ($0.json["messages"] as? [[String: String]])?.last?["content"] ?? "" }
        check(summary == "Combined." && sent.dropLast().joined() == transcript, "Long transcript parts")
        check(sent.last == (0..<segmentCount).map { "Notes \($0)" }.joined(separator: "\n\n"), "Combined notes")

        let long = String(repeating: sentence, count: 60)
        let shortened = RecordingSummaryWriter.shortened(long)
        check(shortened.count <= 2_000 && shortened.hasSuffix(".") && long.hasPrefix(shortened), "Shortened summary")
    }

    static func checkAddresses() {
        let addresses = [
            "localhost:8000": "http://localhost:8000/v1", "192.168.1.20:1234/": "http://192.168.1.20:1234/v1",
            "https://models.example.com": "https://models.example.com/v1", "http://localhost:8000/v1/": "http://localhost:8000/v1",
            "http://localhost:8000/v1/chat/completions": "http://localhost:8000/v1", "https://example.com/openai/v1": "https://example.com/openai/v1",
        ]
        for (typed, address) in addresses { check(SummaryConfiguration.customBaseURL(typed)?.absoluteString == address, "Address \(typed)") }
        for typed in ["", "   ", "ftp://example.com", "two words"] { check(SummaryConfiguration.customBaseURL(typed) == nil, "Rejected address \(typed)") }
        check(!configuration(.openAI, key: "").isComplete && !configuration(.cloudflare, account: "").isComplete && configuration(.custom, key: "").isComplete, "Complete settings")
        check(configuration(.custom, server: "localhost:8000").remoteDestination == nil && configuration(.custom).remoteDestination == "192.168.1.20" && configuration(.vercel).remoteDestination == "Vercel" && configuration(.ollama).remoteDestination == nil, "Transcript destination")
    }

    static func main() async throws {
        URLProtocol.registerClass(ScriptedServer.self)
        checkAddresses()
        try await checkRequests()
        await checkFailures()
        try await checkModelLists()
        try await checkLongTranscripts()
        check(ScriptedServer.replies.withLock(\.isEmpty), "Unused replies")
        print("Summary provider checks passed.")
    }
}
