
import AppKit

nonisolated enum CaptureCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case code, design, website, document, chat, email, data, error, receipt, social, media, settings, other

    var id: Self { self }

    var title: String {
        switch self {
        case .code: "Code"
        case .design: "Design"
        case .website: "Websites"
        case .document: "Documents"
        case .chat: "Conversations"
        case .email: "Email"
        case .data: "Charts & Data"
        case .error: "Errors"
        case .receipt: "Receipts & Orders"
        case .social: "Social"
        case .media: "Photos & Video"
        case .settings: "Settings"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .code: "apple.terminal.fill"
        case .design: "paintpalette"
        case .website: "globe"
        case .document: "doc.text"
        case .chat: "bubble.left.and.bubble.right"
        case .email: "envelope"
        case .data: "chart.bar"
        case .error: "exclamationmark.triangle"
        case .receipt: "receipt"
        case .social: "person.2"
        case .media: "photo.on.rectangle.angled"
        case .settings: "gearshape"
        case .other: "photo.stack"
        }
    }

    var guidance: String {
        switch self {
        case .code: "source code, terminals, IDEs, diffs, logs, developer tools"
        case .design: "UI designs, mockups, design tools, icons, typography, layouts"
        case .website: "web pages, landing pages, articles in a browser, search results"
        case .document: "documents, notes, PDFs, wikis, slides, long-form text"
        case .chat: "chat and messaging threads, comments, DMs"
        case .email: "email messages and inboxes"
        case .data: "spreadsheets, tables, charts, dashboards, analytics"
        case .error: "error messages, crash reports, warnings, failed builds, alerts"
        case .receipt: "receipts, invoices, orders, payments, bookings, tickets"
        case .social: "social media posts, profiles and feeds"
        case .media: "photos, video frames, artwork, maps, games"
        case .settings: "settings, preferences, system dialogs, configuration screens"
        case .other: "anything that fits none of the others"
        }
    }
}

nonisolated struct CaptureTextLine: Codable, Sendable, Equatable {
    var text: String
    var box: CGRect?
}

nonisolated struct CaptureTextLines: Codable, Sendable, Equatable, RandomAccessCollection {
    private(set) var text = ""
    private var ends: [UInt32] = []
    private var boxes: [Float] = []

    init() {}

    init(_ lines: [CaptureTextLine]) {
        text = lines.map(\.text).joined(separator: "\n")
        ends.reserveCapacity(lines.count)
        boxes.reserveCapacity(lines.count * 4)
        var offset = 0
        for line in lines {
            offset += line.text.utf8.count
            ends.append(UInt32(offset))
            let box = line.box
            boxes += box.map { [Float($0.minX), Float($0.minY), Float($0.width), Float($0.height)] } ?? [.nan, .nan, .nan, .nan]
            offset += 1
        }
    }

    init(from decoder: Decoder) throws {
        self.init(try [CaptureTextLine](from: decoder))
    }

    func encode(to encoder: Encoder) throws {
        try Array(self).encode(to: encoder)
    }

    var startIndex: Int { 0 }
    var endIndex: Int { ends.count }

    subscript(position: Int) -> CaptureTextLine {
        let utf8 = text.utf8
        let start = position == 0 ? 0 : Int(ends[position - 1]) + 1
        let lower = utf8.index(utf8.startIndex, offsetBy: start)
        let upper = utf8.index(lower, offsetBy: Int(ends[position]) - start)
        let i = position * 4
        let box = boxes[i].isNaN ? nil : CGRect(x: CGFloat(boxes[i]), y: CGFloat(boxes[i + 1]),
                                                width: CGFloat(boxes[i + 2]), height: CGFloat(boxes[i + 3]))
        return CaptureTextLine(text: String(decoding: utf8[lower..<upper], as: UTF8.self), box: box)
    }
}

nonisolated struct CaptureAnalysis: Codable, Sendable, Equatable {
    enum Classifier: String, Codable, Sendable {
        case model
        case rules
    }

    static let currentVersion = 3

    var id: String
    var version = Self.currentVersion
    var fingerprint: String
    var lines = CaptureTextLines()
    var textRecognitionNeedsRetry: Bool?
    var transcript: String?
    var category: CaptureCategory?
    var title: String?
    var keywords: [String] = []
    var platform: CapturePlatform?
    var interfaceKind: CaptureInterfaceKind?
    var visualDescription: String?
    var appearance: CaptureAppearance?
    var colors: [CaptureColor] = []
    var imageLabels: [String] = []
    var classifier: Classifier?
    var modelDeclined = false
    var hasFeaturePrint = false
    var deferredAnalysis: CaptureDeferredAnalysis?
    var metadataRepair: CaptureMetadataRepairProvenance?
    var sourceIdentity: ScreenshotFileIdentity?
    var pixelFingerprint: String?
    var historicalSearch: CaptureHistoricalSearch?
    var authoritativeSearchFields: Set<String>?

    var text: String { lines.text }

    mutating func retireHistoricalFields(_ names: Set<String>) {
        historicalSearch?.retire(names)
        if historicalSearch?.fields.isEmpty == true { historicalSearch = nil }
    }

    func matchesSource(at url: URL) -> Bool {
        guard ScreenshotMetadataWriter.fingerprint(at: url) == fingerprint else { return false }
        if let expected = sourceIdentity ?? metadataRepair?.inferredIdentity {
            return expected.matchesSource(at: url, pixelFingerprint: pixelFingerprint)
        }
        return true
    }

    var colorNames: [String] {
        var seen = Set<String>()
        return colors.map(\.name).filter { seen.insert($0).inserted }
    }
}

nonisolated extension CaptureAnalysis {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        fingerprint = try container.decode(String.self, forKey: .fingerprint)
        lines = try container.decodeIfPresent(CaptureTextLines.self, forKey: .lines) ?? CaptureTextLines()
        textRecognitionNeedsRetry = try container.decodeIfPresent(Bool.self, forKey: .textRecognitionNeedsRetry)
        transcript = try container.decodeIfPresent(String.self, forKey: .transcript)
        category = try container.decodeIfPresent(CaptureCategory.self, forKey: .category)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        keywords = try container.decodeIfPresent([String].self, forKey: .keywords) ?? []
        platform = try container.decodeIfPresent(CapturePlatform.self, forKey: .platform)
        interfaceKind = try container.decodeIfPresent(CaptureInterfaceKind.self, forKey: .interfaceKind)
        visualDescription = try container.decodeIfPresent(String.self, forKey: .visualDescription)
        appearance = try container.decodeIfPresent(CaptureAppearance.self, forKey: .appearance)
        colors = try container.decodeIfPresent([CaptureColor].self, forKey: .colors) ?? []
        imageLabels = try container.decodeIfPresent([String].self, forKey: .imageLabels) ?? []
        classifier = try container.decodeIfPresent(Classifier.self, forKey: .classifier)
        modelDeclined = try container.decodeIfPresent(Bool.self, forKey: .modelDeclined) ?? false
        hasFeaturePrint = try container.decodeIfPresent(Bool.self, forKey: .hasFeaturePrint) ?? false
        deferredAnalysis = try container.decodeIfPresent(CaptureDeferredAnalysis.self, forKey: .deferredAnalysis)
        metadataRepair = try container.decodeIfPresent(CaptureMetadataRepairProvenance.self, forKey: .metadataRepair)
        sourceIdentity = try container.decodeIfPresent(ScreenshotFileIdentity.self, forKey: .sourceIdentity)
        pixelFingerprint = try container.decodeIfPresent(String.self, forKey: .pixelFingerprint)
        historicalSearch = try container.decodeIfPresent(CaptureHistoricalSearch.self, forKey: .historicalSearch)
        authoritativeSearchFields = try container.decodeIfPresent(Set<String>.self, forKey: .authoritativeSearchFields)
    }
}

nonisolated enum CapturePlatform: String, Codable, CaseIterable, Sendable {
    case macos, ios, ipados, android, web, terminal, none

    var guidance: String {
        switch self {
        case .macos: "a Mac app, Mac window, menu bar, sidebar, toolbar, menu or Mac system dialog; most captures are Mac interfaces, dark or light"
        case .ios: "an iPhone screen, recognizable by an iPhone status bar with the time and battery, a home indicator, or a tall narrow phone layout; text that mentions iOS does not make a capture an iPhone screen"
        case .ipados: "an iPad screen, recognizable by an iPad status bar or iPad layout"
        case .android: "an Android screen, recognizable by an Android status bar or navigation bar"
        case .web: "a web page or web app shown in a browser"
        case .terminal: "a window of a terminal emulator"
        case .none: "no software interface, such as a photo, artwork or a video frame"
        }
    }

    static let modelChoices = allCases.filter { $0 != .terminal }

    static let terminalBundleIdentifiers: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "dev.warp.Warp-Stable",
        "com.github.wez.wezterm",
        "net.kovidgoyal.kitty",
        "org.alacritty",
        "com.termius-dmg.mac",
        "com.superlogical.rex",
    ]

    static func resolved(_ modelPlatform: CapturePlatform?, bundleIdentifier: String?) -> CapturePlatform? {
        guard let bundleIdentifier, terminalBundleIdentifiers.contains(bundleIdentifier),
              modelPlatform != CapturePlatform.none else { return modelPlatform }
        return .terminal
    }
}

nonisolated enum CaptureInterfaceKind: String, Codable, CaseIterable, Sendable {
    case fullScreen = "full_screen"
    case window
    case panel
    case dialog
    case menu
    case notification
    case deviceScreen = "device_screen"
    case notInterface = "not_interface"

    var guidance: String {
        switch self {
        case .fullScreen: "the whole screen, with the menu bar or several windows"
        case .window: "one whole app or browser window"
        case .panel: "part of a window, such as a sidebar, toolbar, list, card, form or single control"
        case .dialog: "an alert, sheet, modal, popover or permission prompt"
        case .menu: "a menu, dropdown, context menu or command palette"
        case .notification: "a notification, banner or toast"
        case .deviceScreen: "a phone or tablet screen"
        case .notInterface: "no software interface, such as a photo, artwork or a video frame"
        }
    }
}

nonisolated enum CaptureAppearance: String, Codable, CaseIterable, Sendable {
    case dark, light, mixed
}

nonisolated struct CaptureColor: Codable, Sendable, Equatable {
    var hex: String
    var name: String
    var share: Double
}

nonisolated enum CaptureCategoryRules {
    static func category(source: CaptureSource?, text: String, isVideo: Bool) -> CaptureCategory {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        if hits(errorWords, in: folded) >= 2 { return .error }
        if hits(receiptWords, in: folded) >= 2, folded.range(of: #"[$€£¥₹]\s?\d"#, options: .regularExpression) != nil {
            return .receipt
        }
        if let category = appCategory(source) { return category }
        if hits(codeWords, in: folded) >= 3 { return .code }
        if isVideo { return .media }
        return folded.count > 400 ? .document : .other
    }

    private static func hits(_ words: [String], in text: String) -> Int {
        words.reduce(0) { $0 + (text.contains($1) ? 1 : 0) }
    }

    private static let errorWords = ["error", "exception", "failed", "fatal", "traceback", "stack trace", "crash", "warning:", "undefined"]
    private static let receiptWords = ["total", "subtotal", "invoice", "receipt", "order", "paid", "payment", "tax", "amount due"]
    private static let codeWords = ["func ", "return ", "import ", "const ", "let ", "class ", "def ", "=> ", "();", "{", "}"]

    private static func appCategory(_ source: CaptureSource?) -> CaptureCategory? {
        guard let source else { return nil }
        let id = source.bundleIdentifier?.lowercased() ?? ""
        let name = source.appName.lowercased()
        func matches(_ needles: [String]) -> Bool { needles.contains { id.contains($0) || name.contains($0) } }
        if matches(["xcode", "terminal", "iterm", "vscode", "visualstudio", "cursor", "ghostty", "zed", "jetbrains", "warp", "sublime", "nova", "tower", "fork", "github"]) { return .code }
        if matches(["figma", "sketch", "pixelmator", "photoshop", "illustrator", "affinity", "framer", "spline", "rive"]) { return .design }
        if matches(["slack", "messages", "ichat", "discord", "whatsapp", "telegram", "signal", "teams", "messenger"]) { return .chat }
        if matches(["mail", "outlook", "spark", "mimestream", "superhuman", "airmail"]) { return .email }
        if matches(["numbers", "excel", "tableplus", "sequel", "datagrip"]) { return .data }
        if matches(["pages", "word", "notes", "notion", "obsidian", "bear", "craft", "preview", "acrobat", "keynote", "powerpoint", "textedit"]) { return .document }
        if matches(["safari", "chrome", "firefox", "arc", "edge", "brave", "orion", "opera", "dia"]) { return .website }
        if matches(["photos", "quicktime", "music", "tv", "maps", "iina", "vlc"]) { return .media }
        if matches(["systempreferences", "systemsettings", "system settings"]) { return .settings }
        if matches(["twitter", "tweetbot", "ivory", "mastodon", "threads", "bluesky"]) { return .social }
        return appStoreCategory(id)
    }

    private static func appStoreCategory(_ bundleIdentifier: String) -> CaptureCategory? {
        guard !bundleIdentifier.isEmpty,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier),
              let declared = Bundle(url: url)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
        else { return nil }
        switch declared.replacingOccurrences(of: "public.app-category.", with: "") {
        case "developer-tools": return .code
        case "graphics-design": return .design
        case "photography", "video", "music", "entertainment", "games": return .media
        case "social-networking": return .social
        case "productivity", "business", "reference", "education": return .document
        case "finance": return .data
        default: return nil
        }
    }
}
