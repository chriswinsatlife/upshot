import Foundation

nonisolated enum CaptureMarkdownMirror {
    static var defaultDirectory: URL {
        UpshotStorage.applicationSupportDirectory
            .appendingPathComponent("Markdown Index", isDirectory: true)
    }

    struct SyncSummary: Sendable {
        let directory: URL
        let written: Int
        let unchanged: Int
        let removed: Int
        let total: Int

        var jsonValue: JSONValue {
            [
                "directory": .string(directory.path),
                "written": .number(Double(written)),
                "unchanged": .number(Double(unchanged)),
                "removed": .number(Double(removed)),
                "total": .number(Double(total)),
            ]
        }
    }

    static func sync(records: [CaptureSearchRecord], to directory: URL = defaultDirectory) throws -> SyncSummary {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        var expectedNames = Set<String>()
        var written = 0
        var unchanged = 0

        for record in records {
            let safeID = record.id.replacingOccurrences(of: "/", with: "_")
            let fileName = "\(safeID).md"
            expectedNames.insert(fileName)
            let fileURL = directory.appendingPathComponent(fileName)
            let content = renderMarkdown(for: record)
            if let existing = try? String(contentsOf: fileURL, encoding: .utf8), existing == content {
                unchanged += 1
                continue
            }
            try Data(content.utf8).write(to: fileURL, options: .atomic)
            written += 1
        }

        var removed = 0
        if let existingFiles = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for file in existingFiles where file.pathExtension == "md" && !expectedNames.contains(file.lastPathComponent) {
                try? fileManager.removeItem(at: file)
                removed += 1
            }
        }

        return SyncSummary(
            directory: directory,
            written: written,
            unchanged: unchanged,
            removed: removed,
            total: records.count
        )
    }

    private static func renderMarkdown(for record: CaptureSearchRecord) -> String {
        let iso = ISO8601DateFormatter()
        var lines: [String] = ["---"]
        lines.append("id: \(yamlQuoted(record.id))")
        lines.append("kind: \(yamlQuoted(record.kind))")
        lines.append("name: \(yamlQuoted(record.name))")
        lines.append("path: \(yamlQuoted(record.path))")
        lines.append("created_at: \(yamlQuoted(iso.string(from: record.createdAt)))")
        if let app = record.appName, !app.isEmpty { lines.append("app: \(yamlQuoted(app))") }
        if let bundle = record.bundleIdentifier, !bundle.isEmpty { lines.append("bundle_id: \(yamlQuoted(bundle))") }
        if let window = record.windowTitle, !window.isEmpty { lines.append("window: \(yamlQuoted(window))") }
        if let url = record.url, !url.isEmpty { lines.append("url: \(yamlQuoted(url))") }
        if let domain = record.domain, !domain.isEmpty { lines.append("domain: \(yamlQuoted(domain))") }
        if let doc = record.documentPath, !doc.isEmpty { lines.append("document_path: \(yamlQuoted(doc))") }
        if let repo = record.repoName, !repo.isEmpty { lines.append("repo: \(yamlQuoted(repo))") }
        if let root = record.repoRoot, !root.isEmpty { lines.append("repo_root: \(yamlQuoted(root))") }
        if let branch = record.gitBranch, !branch.isEmpty { lines.append("branch: \(yamlQuoted(branch))") }
        if let category = record.category, !category.isEmpty { lines.append("category: \(yamlQuoted(category))") }
        if let title = record.aiTitle, !title.isEmpty { lines.append("ai_title: \(yamlQuoted(title))") }
        if !record.keywords.isEmpty {
            let list = record.keywords.map(yamlQuoted).joined(separator: ", ")
            lines.append("tags: [\(list)]")
        }
        lines.append("---")
        lines.append("")
        lines.append("# \(record.aiTitle ?? record.name)")
        lines.append("")
        var meta: [String] = []
        if let app = record.appName, !app.isEmpty { meta.append("**App:** \(app)") }
        if let url = record.url, !url.isEmpty { meta.append("**URL:** \(url)") }
        if let repo = record.repoName, !repo.isEmpty {
            let suffix = record.gitBranch.map { " (`\($0)`)" } ?? ""
            meta.append("**Repo:** \(repo)\(suffix)")
        }
        if let category = record.category, !category.isEmpty { meta.append("**Category:** \(category)") }
        meta.append("**File:** `\(record.path)`")
        lines.append(meta.joined(separator: "  \n"))

        if let ocr = record.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !ocr.isEmpty {
            lines.append("")
            lines.append("## Recognized Text")
            lines.append("")
            lines.append(ocr)
        }
        if let transcript = record.transcript?.trimmingCharacters(in: .whitespacesAndNewlines), !transcript.isEmpty {
            lines.append("")
            lines.append("## Transcript")
            lines.append("")
            lines.append(transcript)
        }
        lines.append("")
        return lines.joined(separator: "\n")
    }

    private static func yamlQuoted(_ raw: String) -> String {
        let escaped = raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "\"\(escaped)\""
    }
}
