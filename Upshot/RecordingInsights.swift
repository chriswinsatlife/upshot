import AppKit
import Foundation

@MainActor
enum RecordingInsights {
    private struct Action: Codable {
        let label: String
        let url: String
    }

    private struct Report: Decodable {
        struct Visit: Decodable {
            let started: String
            let watched: Int
            let clicked: Int
        }
        let plays: Int
        let average: Double
        let completed: Int
        let clicks: Int
        let action: Action?
        let recent: [Visit]
    }

    private enum ReportError: LocalizedError {
        case invalidLink, unavailable, rejected
        var errorDescription: String? {
            switch self {
            case .invalidLink: "This recording belongs to a different sharing service or has an invalid link."
            case .unavailable: "Could not load this recording. Check your Cloud connection and update the sharing service."
            case .rejected: "The link could not be saved. Use a short label and an HTTPS address."
            }
        }
    }

    static func show(link: String) {
        Task {
            do {
                let credentials = CloudCredentialStore.shared.snapshot()
                let base = credentials.workerURL.trimmingCharacters(in: .whitespacesAndNewlines)
                guard credentials.isConfigured,
                      let worker = URL(string: base.contains("://") ? base : "https://" + base),
                      let shared = URL(string: link),
                      shared.scheme == worker.scheme, shared.host == worker.host, shared.port == worker.port,
                      let id = shared.pathComponents.last, id.range(of: "^(?:[a-f0-9]{8}|[a-z0-9]{16}|[a-f0-9]{32})$", options: .regularExpression) != nil
                else { throw ReportError.invalidLink }
                var request = URLRequest(url: worker.appending(path: "api/insights").appending(path: id))
                request.setValue("Bearer " + credentials.uploadToken, forHTTPHeaderField: "Authorization")
                request.cachePolicy = .reloadIgnoringLocalCacheData
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ReportError.unavailable }
                let report = try JSONDecoder().decode(Report.self, from: data)
                let dialog = NSAlert()
                dialog.messageText = "Recording insights"
                let visits = report.recent.map {
                    "\($0.started) UTC · \($0.watched)%" + ($0.clicked == 1 ? " · clicked" : "")
                }
                dialog.informativeText = ([
                    "Plays: \(report.plays) · Average watched: \(report.average)%",
                    "Watched at least 95%: \(report.completed) · Link clicks: \(report.clicks)",
                    "Each visit counts once. Skipped sections do not count as watched.",
                    report.action.map { "\($0.label) · \($0.url)" } ?? "No action link",
                    visits.isEmpty ? "" : "Recent visits"
                ] + visits).joined(separator: "\n")
                dialog.addButton(withTitle: "Done")
                dialog.addButton(withTitle: "Set Action Link…")
                if report.action != nil { dialog.addButton(withTitle: "Remove Link") }
                let selection = dialog.runModal()
                guard selection != .alertFirstButtonReturn else { return }
                let action: Action?
                if selection == .alertSecondButtonReturn {
                    guard let label = prompt("Button label", value: report.action?.label ?? "Learn more"),
                          let url = prompt("HTTPS destination", value: report.action?.url ?? "https://") else { return }
                    action = Action(label: label, url: url)
                } else if selection == .alertThirdButtonReturn {
                    action = nil
                } else { return }
                request.httpMethod = "PUT"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONEncoder().encode(action)
                let (_, saved) = try await URLSession.shared.data(for: request)
                guard (saved as? HTTPURLResponse)?.statusCode == 200 else { throw ReportError.rejected }
                show(link: link)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    private static func prompt(_ message: String, value: String) -> String? {
        let alert = NSAlert()
        alert.messageText = message
        let field = NSTextField(string: value)
        field.setFrameSize(NSSize(width: 320, height: field.fittingSize.height))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }
}
