import Foundation

/// Build viewer text only from narration retained in the rendered cut.
nonisolated struct RecordingHandoff {
    struct Cue: Codable {
        let start: Double
        let end: Double
        let text: String
    }
    struct Chapter: Codable {
        let start: Double
        let title: String
    }
    struct Transcript: Encodable {
        let cues: [Cue]
        let words: [Cue]?
    }

    let transcript: Transcript
    let chapters: [Chapter]
    let summary: String
    private let unfinishedEnding: Cue?
    var completedCues: ArraySlice<Cue> {
        transcript.cues.dropLast(unfinishedEnding == nil ? 0 : 1)
    }
    var title: String { chapters.first?.title ?? "Recording" }

    static func includesNarration(replaced: Bool, volume: Double, removeAudio: Bool) -> Bool {
        !replaced && volume.isFinite && volume > 0 && !removeAudio
    }

    static func hasAutomaticName(_ name: String) -> Bool {
        name.range(of: #"^Upshot_[0-9]{4}(?:-[0-9]{2}){5}_[0-9a-fA-F]{6}$"#, options: .regularExpression) != nil
    }

    init?(cues: [RecordingSubtitleCue], words: [RecordingTranscriptWord], timeline: RecordingClipTimeline?) {
        var mapped: [Cue] = []
        var timedWords: [Cue] = []
        let muted = Set(timeline?.segments.filter(\.muted).map(\.id) ?? [])
        let ordered = words.sorted { $0.start < $1.start }
        for cue in cues where cue.end > cue.start && cue.start >= 0 {
            let text = Self.clean(cue.text)
            guard !text.isEmpty else { continue }
            let first = ordered.partitioningWord(start: cue.start - 0.001)
            let originals = ordered[first...].prefix { $0.start < cue.end - 0.001 }
            // Never restore a corrected or redacted word from the original transcript.
            let matches = Self.clean(originals.map(\.text).joined()) == text
            guard let timeline else {
                mapped.append(Cue(start: cue.start, end: cue.end, text: text))
                if matches {
                    timedWords += originals.map { Cue(start: $0.start, end: $0.end, text: $0.text) }
                }
                continue
            }
            let slices = timeline.slices(overlapping: cue.start, sourceEnd: cue.end)
            // Transcript cuts rewrite the cue but retain the original timed words for undo.
            // Compare against the same surviving text before using any original word.
            let runs = Self.audibleRuns(slices, muted: muted)
            let aligned = matches || Self.clean(originals.filter {
                timeline.editorTime(forSourceTime: $0.midpoint) != nil
            }.map(\.text).joined()) == text || Self.clean(originals.filter { word in
                runs.contains { run in
                    guard let start = run.first, let end = run.last else { return false }
                    return word.start >= start.sourceStart - 0.001 && word.end <= end.sourceEnd + 0.001
                }
            }.map(\.text).joined()) == text

            for run in runs {
                guard let start = run.first, let end = run.last else { continue }
                let whole = start.sourceStart == cue.start && end.sourceEnd == cue.end
                let kept = originals.filter {
                    $0.start >= start.sourceStart - 0.001 && $0.end <= end.sourceEnd + 0.001
                }
                // With no reliable word alignment a clipped cue may contain removed speech.
                guard whole || (aligned && !kept.isEmpty) else { continue }
                let visible = whole ? text : Self.clean(kept.map(\.text).joined())
                guard !visible.isEmpty else { continue }
                mapped.append(Cue(start: start.editorStart, end: end.editorEnd, text: visible))
                if aligned {
                    for word in kept {
                        let lower = Self.project(word.start, through: run)
                        let upper = Self.project(word.end, through: run)
                        if upper > lower { timedWords.append(Cue(start: lower, end: upper, text: word.text)) }
                    }
                }
            }
        }
        mapped.sort { $0.start < $1.start }
        guard let first = mapped.first else { return nil }
        transcript = Transcript(cues: mapped, words: timedWords.isEmpty ? nil : timedWords.sorted { $0.start < $1.start })
        // Select spoken section openings. No generation service receives the narration.
        // Speech recognition can end with an ellipsis when the source stops
        // mid-sentence. Preserve the transcript, but separate it from the steps.
        let tail = mapped.last
        let unfinished = tail.flatMap { cue in
            cue.text.hasSuffix("...") || cue.text.hasSuffix("…") ? cue : nil
        }
        unfinishedEnding = unfinished
        if unfinished != nil { mapped.removeLast() }
        guard !mapped.isEmpty else {
            chapters = []
            summary = ""
            return
        }
        var headings = [Chapter(start: 0, title: Self.short(first.text))]
        var excerpts = [first.text]
        var end = first.end
        for cue in mapped.dropFirst() {
            let elapsed = cue.start - (headings.last?.start ?? 0)
            let transition = cue.text.range(of: #"^(next|finally|step \d+|now let|then|first|second)\b"#,
                                             options: [.regularExpression, .caseInsensitive]) != nil
            if elapsed >= 60 || (elapsed >= 12 && (cue.start - end >= 1.5 || transition)) {
                headings.append(Chapter(start: cue.start, title: Self.short(cue.text)))
                excerpts.append(cue.text)
            }
            end = cue.end
        }
        chapters = headings
        if excerpts.count == 1, let last = mapped.last, last.text != first.text { excerpts.append(last.text) }
        let selections = excerpts.count <= 3 ? excerpts : [excerpts[0], excerpts[excerpts.count / 2], excerpts[excerpts.count - 1]]
        summary = String(selections.joined(separator: " … ").prefix(900))
    }

    private typealias Slice = RecordingClipTimeline.Slice

    // A split (even with a speed change) doesn't remove any speech. Gaps in
    // either timeline, repeated footage and muted sections must stay separate.
    private static func audibleRuns(_ slices: [Slice], muted: Set<UUID>) -> [[Slice]] {
        var runs: [[Slice]] = []
        for slice in slices where !muted.contains(slice.segmentID) {
            if let previous = runs.last?.last, previous.sourceEnd == slice.sourceStart,
               abs(previous.editorEnd - slice.editorStart) < 0.000_001 {
                runs[runs.count - 1].append(slice)
            } else {
                runs.append([slice])
            }
        }
        return runs
    }

    private static func project(_ time: Double, through run: [Slice]) -> Double {
        for slice in run where time <= slice.sourceEnd {
            let fraction = max(0, time - slice.sourceStart) / (slice.sourceEnd - slice.sourceStart)
            return slice.editorStart + fraction * (slice.editorEnd - slice.editorStart)
        }
        return run.last?.editorEnd ?? 0
    }

    static func captionAfterCut(
        text: String, original: [RecordingTranscriptWord],
        before: [RecordingTranscriptWord], after: [RecordingTranscriptWord]
    ) -> String {
        let displayed = clean(text)
        guard !displayed.isEmpty else { return "" }
        if displayed == clean(original.map(\.text).joined()) || displayed == clean(before.map(\.text).joined()) {
            return clean(after.map(\.text).joined())
        }
        return ""
    }

    private static func clean(_ value: String) -> String {
        value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func short(_ text: String) -> String {
        guard text.count > 72 else { return text }
        let prefix = text.prefix(71)
        return String(prefix.prefix(upTo: prefix.lastIndex(of: " ") ?? prefix.endIndex)) + "…"
    }

    private static func stamp(_ seconds: Double) -> String {
        let value = Int(seconds.rounded(.down))
        return String(format: "%02d:%02d", value / 60, value % 60)
    }

    var guide: String {
        var lines = ["# " + title, "", summary, "", "## Walkthrough", ""]
        var step = 0
        var section = 0
        var group = ""
        var start = 0.0
        func finishStep() {
            guard !group.isEmpty else { return }
            step += 1
            lines.append("\(step). [\(Self.stamp(start))] \(group)")
            group = ""
        }
        for cue in completedCues {
            if section < chapters.count, cue.start >= chapters[section].start {
                finishStep()
                if chapters.count > 1 { lines += ["", "### " + chapters[section].title, ""] }
                section += 1
            }
            if group.isEmpty { start = cue.start }
            group += (group.isEmpty ? "" : " ") + cue.text
            if group.count >= 220 || ".!?。！？".contains(group.last ?? " ") { finishStep() }
        }
        finishStep()
        if let ending = unfinishedEnding {
            lines += ["", "> Check the last caption at [\(Self.stamp(ending.start))]. It may be incomplete.", "> \(ending.text)"]
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

private extension Array where Element == RecordingTranscriptWord {
    nonisolated func partitioningWord(start: TimeInterval) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = low + (high - low) / 2
            if self[middle].start < start { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
