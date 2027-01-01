import Foundation

nonisolated enum RecordingSummaryUploader {
    private enum UploadError: LocalizedError {
        case workerOutdated

        var errorDescription: String? {
            "The Cloudflare Worker needs an update to show summaries."
        }
    }

    @concurrent
    static func uploadSummary(
        uploadID: String,
        uploadedFileURL: URL,
        narration: CloudSidecarUploader.Narration,
        configuration: SummaryConfiguration,
        creds: CloudCredentials
    ) async {
        let started = ContinuousClock.now
        var fields = ["provider": configuration.provider.rawValue, "model": configuration.model]
        do {
            guard let transcript = try await transcript(uploadedFileURL: uploadedFileURL, narration: narration) else {
                AppLog.event("recording", "share_summary_skipped", fields: fields.merging(["reason": "no_speech"]) { $1 })
                return
            }
            let summary = try await RecordingSummaryWriter.summary(of: transcript, configuration: configuration)
            let stored = try await CloudSidecarUploader.postAssets(
                uploadID: uploadID, fields: [("summary", summary)], files: [], creds: creds
            )
            guard stored.contains("summary") else { throw UploadError.workerOutdated }
            fields["transcript_characters"] = String(transcript.count)
            fields["summary_characters"] = String(summary.count)
            fields["seconds"] = String((ContinuousClock.now - started).components.seconds)
            AppLog.event("recording", "share_summary_uploaded", fields: fields)
            await MainActor.run { SummarySettingsStore.shared.lastFailure = nil }
        } catch is CancellationError {
            return
        } catch {
            fields["error"] = AppLog.error(error)
            AppLog.event("recording", "share_summary_failed", fields: fields)
            let message = error.localizedDescription
            await MainActor.run {
                SummarySettingsStore.shared.lastFailure = message
                CaptureTextFeedbackPresenter.shared.showFailure(title: "Summary not written", detail: message, displayID: nil)
            }
        }
    }

    private static func transcript(
        uploadedFileURL: URL,
        narration: CloudSidecarUploader.Narration
    ) async throws -> String? {
        let handoff: RecordingHandoff
        switch narration {
        case .omitted:
            return nil
        case .captions(let saved):
            handoff = saved
        case .transcribeMovie:
            do {
                let transcript = try await RecordingTranscriptionService.transcribe(screenMovieURL: uploadedFileURL)
                guard let generated = RecordingHandoff(cues: transcript.cues, words: [], timeline: nil) else {
                    return nil
                }
                handoff = generated
            } catch RecordingTranscriptionService.TranscriptionError.noNarrationTrack {
                return nil
            }
        }
        return spoken(handoff.completedCues.map(\.text).joined(separator: "\n"))
    }

    private static func spoken(_ text: String) -> String? {
        text.contains(where: \.isLetter) ? text : nil
    }
}
