import Foundation

nonisolated enum RecordingSummaryWriter {
    static let maximumLength = 2_000
    private static let charactersPerToken = 3
    private static let reservedTokens = 1_500
    private static let maximumCombiningRounds = 4

    @concurrent
    static func summary(of transcript: String, configuration: SummaryConfiguration) async throws -> String {
        let window = await SummaryModelClient.contextWindow(configuration: configuration)
        let answer = try await answer(for: transcript, configuration: configuration, contextWindow: window)
        return shortened(answer)
    }

    @concurrent
    static func verify(configuration: SummaryConfiguration) async throws {
        _ = try await SummaryModelClient.answer(
            instructions: RecordingSummaryPrompt.summary, input: "This recording tests the connection.", configuration: configuration
        )
    }

    private static func answer(for transcript: String, configuration: SummaryConfiguration, contextWindow: Int?) async throws -> String {
        guard let contextWindow else {
            return try await SummaryModelClient.answer(
                instructions: RecordingSummaryPrompt.summary, input: transcript, configuration: configuration
            )
        }
        let limit = max(contextWindow - reservedTokens, contextWindow / 4) * charactersPerToken
        guard transcript.count > limit else {
            return try await SummaryModelClient.answer(
                instructions: RecordingSummaryPrompt.summary, input: transcript, configuration: configuration, contextWindow: contextWindow
            )
        }
        var notes = transcript
        for _ in 0..<maximumCombiningRounds where notes.count > limit {
            var written: [String] = []
            for segment in segments(of: notes, limit: limit) {
                try Task.checkCancellation()
                written.append(try await SummaryModelClient.answer(
                    instructions: RecordingSummaryPrompt.partialNotes, input: segment, configuration: configuration, contextWindow: contextWindow
                ))
            }
            notes = written.joined(separator: "\n\n")
        }
        guard notes.count <= limit else { throw SummaryModelError.transcriptTooLong }
        return try await SummaryModelClient.answer(
            instructions: RecordingSummaryPrompt.combinedSummary, input: notes, configuration: configuration, contextWindow: contextWindow
        )
    }

    static func segments(of text: String, limit: Int) -> [String] {
        var segments: [String] = []
        var remaining = text[...]
        while remaining.count > limit {
            let window = remaining.prefix(limit)
            let sentenceEnd = window.lastIndex { ".!?\n。！？".contains($0) }.map(window.index(after:))
            let wordEnd = window.lastIndex(where: \.isWhitespace)
            let halfway = window.index(window.startIndex, offsetBy: limit / 2)
            let end = [sentenceEnd, wordEnd].compactMap(\.self).first { $0 > halfway } ?? window.endIndex
            segments.append(String(remaining[..<end]))
            remaining = remaining[end...]
        }
        if !remaining.allSatisfy(\.isWhitespace) { segments.append(String(remaining)) }
        return segments
    }

    static func shortened(_ summary: String) -> String {
        guard summary.count > maximumLength else { return summary }
        let window = summary.prefix(maximumLength - 1)
        if let end = window.lastIndex(where: { ".!?。！？".contains($0) }), window.distance(from: window.startIndex, to: end) > maximumLength / 2 {
            return String(window[...end])
        }
        let end = window.lastIndex(where: \.isWhitespace) ?? window.endIndex
        return String(window[..<end]) + "…"
    }
}
