---
review_status: pending_parent_review
approval_status: not_approved
researched_at: 2026-12-11
evidence_basis: Upshot source inspection, local Upshot SQLite index counts, macOS 27.2 SDK headers and live Vision probe, GitHub source inspection pinned to exact commits, IPTC specification, and peer-reviewed GUI grounding literature
runtime_evaluation: not_performed
---

# Deterministic Capture Metadata vs. Language-Model Tags

## Summary Findings

Capture tagging divides into two distinct ontologies: capture provenance and technical state (how, where, and from which process a file was recorded) and depicted visual semantics (what the rendered pixels show). Established metadata standards and production media systems keep those layers separate because the capturing application frequently differs from the depicted content.

Empirical counts from the local Upshot search index on 2026-12-11 (`1,149` captures: `1,140` screenshots and `9` recordings) demonstrate why deterministic source metadata alone cannot replace a vision-language model on Upshot's draft taxonomy in [capture_taxonomy.md](../../specs/capture_taxonomy.md):

- Application identity is nearly complete (`1,141 / 1,149`, `99.3%` with `app_name` and `bundle_id`; `1,124 / 1,149`, `97.8%` with `window_title`), and OCR text covers `1,115 / 1,149` (`97.0%`).
- Browser URLs, domains, document paths, git repositories, and git branches are `0 / 1,149` (`0.0%`) because the installed app lacks Accessibility permission (`AXIsProcessTrusted()` returns `false`).
- Only `1 / 9` recordings (`11.1%`) has a stored transcript.
- Two container applications account for `61.8%` of all captures: the Helium browser (`net.imput.helium`, `449` captures, `39.1%`) and T3 Code (`com.t3tools.t3code`, `261` captures, `22.7%`). Inside a browser or multi-purpose desktop shell, process metadata cannot distinguish a settings modal, an error card, a code diff, an article, a chart, or a screenshot of an iPhone interface.

At the same time, Upshot already computes high-precision deterministic facts at capture time and discards them before storage, including `ScreenshotCaptureMetadata` (`captureType`, `bounds`, `sourceScale`), `AreaCaptureSelectionResult.Kind` (`.fullscreen`, `.window`, `.area`, `.element`, `.scrolling`), `CaptureSourceProbe.selectedWindowBounds`, `AnnotationDocument` edit shapes, and `RecordingSession` manifest and input files (`includesSystemAudio`, `includesMicrophone`, `hasCamera`, `PointerCaptureFile` clicks and keystrokes). Persisting those facts removes redundant LLM guesses, supplies structured priors to the model, and enables deterministic filters outside the 12-question, 2,000-token Foundation Models taxonomy budget.

## Upshot Capture Metadata Audit

### Persisted Deterministic Signals

Inspection of [CaptureSource.swift](../../Upshot/CaptureSource.swift), [CaptureContextProbe.swift](../../Upshot/CaptureContextProbe.swift), [ScreenshotHistoryStore.swift](../../Upshot/ScreenshotHistoryStore.swift), [CaptureLibraryAnalysis.swift](../../Upshot/CaptureLibraryAnalysis.swift), [CaptureVisualTraits.swift](../../Upshot/CaptureVisualTraits.swift), [CaptureLibraryAnalyzer.swift](../../Upshot/CaptureLibraryAnalyzer.swift), [CaptureSearchDatabase.swift](../../Upshot/CaptureSearchDatabase.swift), [RecordingSession.swift](../../Upshot/RecordingSession.swift), and [CaptureLibraryModel.swift](../../Upshot/CaptureLibraryModel.swift) establishes every deterministic signal Upshot persists today:

- Media kind (`screenshot` or `recording`)
  - Source in Upshot: [ScreenshotHistoryStore.swift](../../Upshot/ScreenshotHistoryStore.swift#L13)
  - Persisted Destination: `history.json`, `search.sqlite`
  - Local Index Coverage (2026-12-11): `1,149 / 1,149` (`1,140` screenshots, `9` recordings)
- Pixel dimensions (`width`, `height`) and timestamps
  - Source in Upshot: [ScreenshotHistoryStore.swift](../../Upshot/ScreenshotHistoryStore.swift#L8-L12)
  - Persisted Destination: `history.json`, `search.sqlite`
  - Local Index Coverage (2026-12-11): `1,149 / 1,149`
- Recording duration
  - Source in Upshot: [RecordingSession.swift](../../Upshot/RecordingSession.swift#L236), [ScreenshotHistoryStore.swift](../../Upshot/ScreenshotHistoryStore.swift#L566-L571)
  - Persisted Destination: `capture.json`, `history.json`, `search.sqlite`
  - Local Index Coverage (2026-12-11): `9 / 9` recordings
- `appName`, `bundleIdentifier`, `windowTitle`
  - Source in Upshot: [CaptureSource.swift](../../Upshot/CaptureSource.swift#L5-L8), [AreaCaptureSelection.swift](../../Upshot/AreaCaptureSelection.swift#L768-L783), [ScreenRecordingManager.swift](../../Upshot/ScreenRecordingManager.swift#L54-L68)
  - Persisted Destination: `history.json`, `capture.json`, XMP, `search.sqlite`
  - Local Index Coverage (2026-12-11): `appName` and `bundle_id`: `1,141 / 1,149` (`99.3%`); `window_title`: `1,124 / 1,149` (`97.8%`)
- `url`, `domain`, `documentPath`, `repoName`, `repoRoot`, `gitBranch`
  - Source in Upshot: [CaptureContextProbe.swift](../../Upshot/CaptureContextProbe.swift#L16-L37)
  - Persisted Destination: `history.json`, `capture.json`, XMP, Spotlight, `search.sqlite`
  - Local Index Coverage (2026-12-11): `0 / 1,149` (`0.0%`) when AX trust is absent
- `hasEdits` (annotated screenshot or saved recording project)
  - Source in Upshot: [ScreenshotHistoryStore.swift](../../Upshot/ScreenshotHistoryStore.swift#L300), [CaptureLibraryModel.swift](../../Upshot/CaptureLibraryModel.swift#L388)
  - Persisted Destination: `history.json`, `search.sqlite`
  - Local Index Coverage (2026-12-11): `29 / 1,149` (`2.5%`)
- OCR text and normalized line bounding boxes
  - Source in Upshot: [CaptureLibraryAnalyzer.swift](../../Upshot/CaptureLibraryAnalyzer.swift#L47-L61)
  - Persisted Destination: Library Index JSON, XMP `dc:description`, `search.sqlite`
  - Local Index Coverage (2026-12-11): `1,115 / 1,149` (`97.0%`)
- Recording transcript (`subtitleCues`)
  - Source in Upshot: [CaptureLibraryAnalyzer.swift](../../Upshot/CaptureLibraryAnalyzer.swift#L157-L169)
  - Persisted Destination: Library Index JSON, `search.sqlite`
  - Local Index Coverage (2026-12-11): `1 / 9` recordings (`11.1%`)
- Dominant colors (up to 8 sRGB k-means clusters, 12 color names, area share)
  - Source in Upshot: [CaptureVisualTraits.swift](../../Upshot/CaptureVisualTraits.swift#L30-L59)
  - Persisted Destination: Library Index JSON, `search.sqlite` (v2 schema)
  - Local Index Coverage (2026-12-11): Computed in code; local DB still on v1
- Appearance (`dark`, `light`, `mixed`) from luminance share
  - Source in Upshot: [CaptureVisualTraits.swift](../../Upshot/CaptureVisualTraits.swift#L61-L73)
  - Persisted Destination: Library Index JSON, `search.sqlite` (v2 schema)
  - Local Index Coverage (2026-12-11): Computed in code; local DB still on v1
- Vision image labels (`VNClassifyImageRequest`, precision `0.9` at recall `0.1`, max `5`)
  - Source in Upshot: [CaptureVisualTraits.swift](../../Upshot/CaptureVisualTraits.swift#L75-L88)
  - Persisted Destination: Library Index JSON, `search.sqlite` (v2 schema)
  - Local Index Coverage (2026-12-11): Computed in code; local DB still on v1
- Terminal platform override (9 terminal bundle IDs, guarded by `modelPlatform != .none`)
  - Source in Upshot: [CaptureLibraryAnalysis.swift](../../Upshot/CaptureLibraryAnalysis.swift#L189-L205)
  - Persisted Destination: Library Index JSON, `search.sqlite` (v2 schema)
  - Local Index Coverage (2026-12-11): Active in code
- Rule-based category fallback (OCR keyword counts, bundle/app substring match, `LSApplicationCategoryType`)
  - Source in Upshot: [CaptureLibraryAnalysis.swift](../../Upshot/CaptureLibraryAnalysis.swift#L242-L296)
  - Persisted Destination: Fallback when Foundation Models is unavailable or declines
  - Local Index Coverage (2026-12-11): Active in code
- Vision feature print (`VNGenerateImageFeaturePrintRequest`)
  - Source in Upshot: [CaptureLibraryAnalyzer.swift](../../Upshot/CaptureLibraryAnalyzer.swift#L150-L155)
  - Persisted Destination: `Feature Prints.pack`
  - Local Index Coverage (2026-12-11): Active in code

### Signals Already Captured by Upshot and Discarded before Indexing

Code inspection reveals six deterministic signal groups that Upshot already acquires during capture or editing and drops before [ScreenshotHistoryStore.swift](../../Upshot/ScreenshotHistoryStore.swift) or [CaptureLibraryAnalyzer.swift](../../Upshot/CaptureLibraryAnalyzer.swift) indexes the item:

- Screenshot capture mode and geometry. [ScreenshotManager.swift](../../Upshot/ScreenshotManager.swift#L146-L154) builds `ScreenshotCaptureMetadata` containing `captureType` (`.fullscreen`, `.window`, `.area`, `.scrolling`), `bounds`, `sourceScale`, and `cursor`, and [AreaCaptureSelection.swift](../../Upshot/AreaCaptureSelection.swift#L5-L13) distinguishes `.area`, `.element`, `.window(CGWindowID)`, `.fullscreen(CGDirectDisplayID)`, `.scrolling`, and `.recording`. [CaptureCoordinator.swift](../../Upshot/CaptureCoordinator.swift#L335-L342) passes `metadata` to `ScreenshotOutputService.processCapture` and never stores `captureType`, `selection.kind`, `bounds`, `sourceScale`, or `CaptureSourceProbe.selectedWindowBounds` in `ScreenshotHistoryItem` or XMP.
- Non-zero window layers. Both [CaptureSource.swift](../../Upshot/CaptureSource.swift#L108) and [AreaCaptureSelection.swift](../../Upshot/AreaCaptureSelection.swift#L771) filter `CGWindowListCopyWindowInfo` strictly to `kCGWindowLayer == 0`. That filter discards elevated macOS window layers defined in `CoreGraphics/CGWindowLevel.h`: `kCGModalPanelWindowLevelKey`, `kCGPopUpMenuWindowLevelKey`, `kCGMainMenuWindowLevelKey`, `kCGStatusWindowLevelKey`, `kCGFloatingWindowLevelKey`, `kCGOverlayWindowLevelKey`, and `kCGDockWindowLevelKey`. It also ignores owners `Dock` and `Control Center`.
- Annotation and background metadata. When `hasEdits` is true, [AnnotationDocument.swift](../../Upshot/AnnotationDocument.swift#L6-L41) stores exact shape lists (`shapes`), arrow bindings, and `StoredBackground` settings in `.upshot` sidecar files, and [ScreenshotOutputMetadata.swift](../../Upshot/ScreenshotOutputMetadata.swift#L5-L18) writes `Upshot automatic background preset applied` into PNG/TIFF descriptions. Neither reaches the search index or the analyzer prompt, even though evaluation queries in [queries.tsv](../../.local/semantic_search_evaluation/queries.tsv#L14) explicitly search for annotated screenshots (queries 13, 24, and 26).
- Recording manifest and input telemetry. [RecordingSession.swift](../../Upshot/RecordingSession.swift#L232-L255) persists `CaptureManifest` (`includesSystemAudio`, `includesMicrophone`, `cameraWidth`/`cameraHeight`, `pixelScale`, `sourceDisplayID`, `source`) and `hasCamera`, and [RecordingPointerEvents.swift](../../Upshot/RecordingPointerEvents.swift#L4-L52) persists `PointerCaptureFile` (`travel`, `presses`, `keystrokes`). None of those flags is indexed in [CaptureSearchDatabase.swift](../../Upshot/CaptureSearchDatabase.swift) or supplied to [CaptureLibraryAnalyzer.swift](../../Upshot/CaptureLibraryAnalyzer.swift). In addition, [ScreenshotHistoryStore.swift](../../Upshot/ScreenshotHistoryStore.swift#L248-L258) omits `source: manifest?.source` when inserting a recording history entry (recovered later during scanning by [CaptureLibraryModel.swift](../../Upshot/CaptureLibraryModel.swift#L390)).
- Barcode, URL, and sensitive-data detectors already implemented in Upshot. [CaptureCodeRecognizer.swift](../../Upshot/CaptureCodeRecognizer.swift#L21-L57) runs `VNDetectBarcodesRequest` and `NSDataDetector` links on capture, and [SmartRedactionRecognizer.swift](../../Upshot/SmartRedactionRecognizer.swift#L68-L101) implements deterministic regex and Luhn validators for emails, URLs, IPv4 addresses, phone numbers, payment cards, JWTs, API keys (`sk`, `ghp`, `xox`, `AKIA`, `AIza`), and secret key-value pairs. Neither feeds library tags or privacy flags.
- Available `CaptureSource` fields omitted from the LLM prompt. [CaptureLibraryAnalyzer.swift](../../Upshot/CaptureLibraryAnalyzer.swift#L258-L277) passes only `appName`, `windowTitle`, OCR text, and narration to Foundation Models, omitting `bundleIdentifier`, `url`, `domain`, `documentPath`, `repoName`, `gitBranch`, `pixelWidth`/`pixelHeight`, `appearance`, `colors`, and `imageLabels`.

### macOS Platform Capabilities Verified on macOS 27.2 SDK

Direct inspection of the macOS 27.2 SDK headers and a live Swift probe on this machine establishes what native macOS APIs can supply deterministically:

- Accessibility roles and subroles (`HIServices/AXRoleConstants.h`). macOS exposes window semantics (`kAXWindowRole`, `kAXSheetRole`, `kAXPopoverRole`, `kAXMenuRole`, `kAXMenuBarRole`, `kAXStandardWindowSubrole`, `kAXDialogSubrole`, `kAXSystemDialogSubrole`, `kAXFloatingWindowSubrole`, `kAXSystemFloatingWindowSubrole`) and UI control roles (`kAXToolbarRole`, `kAXTabGroupRole`, `kAXSearchFieldSubrole`, `kAXTextFieldRole`, `kAXTextAreaRole`, `kAXSecureTextFieldSubrole`, `kAXButtonRole`, `kAXSwitchSubrole`, `kAXCheckBoxRole`, `kAXPopUpButtonRole`, `kAXMenuButtonRole`, `kAXTableRole`, `kAXOutlineRole`, `kAXSplitGroupRole`, `kAXSliderRole`). Reading these requires `AXIsProcessTrusted() == true`.
- ScreenCaptureKit (`ScreenCaptureKit/SCShareableContent.h`). `SCWindow` exposes `frame`, `title`, `windowLayer`, `owningApplication`, `isOnScreen`, and `isActive`; `SCDisplay` exposes `frame`. Combining capture rectangle bounds with target window `frame` and display `frame` yields exact geometric coverage ratios (`capture_area / display_area` and `capture_area / window_area`) without Accessibility permission.
- Vision image classification (`VNClassifyImageRequest`). A live probe of `VNClassifyImageRequest().supportedIdentifiers()` on macOS 27.2 returns `1,303` identifiers. Exact matches relevant to screenshots and UI include `calendar`, `chart`, `computer`, `dashboard`, `diagram`, `document`, `laptop`, `map`, `phone`, `receipt`, `screenshot`, `table`, `whiteboard`, and `window`. The taxonomy contains zero operating-system identifiers (`macos`, `ios`, `ipados`, `android`, `web`, `terminal`), zero UI control identifiers (`sidebar`, `toolbar`, `button`, `checkbox`, `toggle`, `dropdown`, `tab_bar`), and zero software-state identifiers (`error`, `alert`, `dialog`, `empty_state`, `onboarding`, `code`, `email`, `chat`).
- Vision structured document recognition (`RecognizeDocumentsRequest`, macOS 26.0+). Inspection of `Vision.swiftinterface` confirms `DocumentObservation.Container` extracts `title`, `paragraphs`, `tables` (with `rows`, `columns`, and `Cell`), `lists` (with `items` and `markerType`), `barcodes`, and `DataDetectorMatch` (`detectedData`) deterministically on device.
- Application bundle metadata (`NSWorkspace` + `Info.plist`). `LSApplicationCategoryType` is readable without permissions for any installed bundle ID, though custom, internal, and unsigned desktop apps often omit it.

## Established Prior Art

### Separating Provenance from Depicted Content in Metadata Standards

The [IPTC Photo Metadata Standard](https://www.iptc.org/std/photometadata/specification/IPTC-PhotoMetadata) separates metadata into administrative, rights, and descriptive groups, leaving technical capture parameters to EXIF. Its core architectural principle is separating creation context from depicted content, exemplified by `Iptc4xmpExt:LocationCreated` (where the camera was) vs. `Iptc4xmpExt:LocationShown` (what appears inside the frame) and `DigitalSourceType` (capture provenance) vs. descriptive keywords and captions.

For screenshots and recordings, the exact analogue is capturing process context (`bundle_id`, `app_name`, `window_title`, `url`, `capture_mode`) vs. depicted interface semantics (`platform`, `interface_kind`, `category`, `screen_purpose`, `components`, `shows_error`). Conflating the two produces systematic errors whenever a browser displays a mobile design mockup, an image viewer opens an iOS screenshot, an email client opens a settings overlay (as in query 43 of [queries.tsv](../../.local/semantic_search_evaluation/queries.tsv#L44)), or iPhone Mirroring renders iOS inside a macOS window.

### Provenance Lattices and Rule-First Cascades in Media Libraries and Document Managers

GitHub API metadata retrieved on 2026-12-11 establishes repository scale (`Immich`: `121,279` stars; `Paperless-ngx`: `49,170` stars; `PhotoPrism`: `40,536` stars; `Screenpipe`: `22,734` stars; `ActivityWatch`: `20,021` stars; `aw-webui`: `159` stars, the official web UI of ActivityWatch).

- PhotoPrism (`photoprism/photoprism`). [index_mediafile.go](https://github.com/photoprism/photoprism/blob/1f31e76169ac97b6a7cab146b9704e23cca04427/internal/photoprism/index_mediafile.go#L485-L766) extracts deterministic media types, EXIF/XMP metadata, portrait orientation, color palette, and chroma before running neural classifiers or vision-language captioning. [label_rule.go](https://github.com/photoprism/photoprism/blob/1f31e76169ac97b6a7cab146b9704e23cca04427/internal/ai/classify/label_rule.go#L1-L24) applies per-label confidence thresholds and category mappings. Most importantly, [src.go](https://github.com/photoprism/photoprism/blob/1f31e76169ac97b6a7cab146b9704e23cca04427/internal/entity/src.go#L22-L90) defines an explicit provenance priority table (`SrcAuto: 1 < SrcFile: 2 < SrcName: 4 < SrcImage: 8 < SrcONNX: 12 < SrcOllama/SrcOpenAI/SrcMeta: 16 < SrcXmp: 32 < SrcManual: 64 < SrcAdmin: 128`) so deterministic metadata, ML outputs, and human edits merge predictably without lower-authority stages overwriting higher-authority ones.
- Paperless-ngx (`paperless-ngx/paperless-ngx`). [matching.py](https://github.com/paperless-ngx/paperless-ngx/blob/1fe50b4b6f1755fc4ddf7de5941e5ff97ecfbdd1/src/documents/matching.py#L46-L259) separates deterministic rule algorithms (`MATCH_NONE`, `MATCH_ANY`, `MATCH_ALL`, `MATCH_LITERAL`, `MATCH_REGEX` via `safe_regex_search`, `MATCH_FUZZY`) from learned prediction (`MATCH_AUTO`) per tag, correspondent, document type, and storage path. Deterministic rules evaluate first with explicit audit logging (`log_reason`), while `MATCH_AUTO` trains exclusively on human-reviewed documents outside the inbox.
- ActivityWatch (`ActivityWatch/aw-webui`). [classes.ts](https://github.com/ActivityWatch/aw-webui/blob/c370522dc7cbd785c27d3a79ce31466092d4ebef/src/util/classes.ts#L102-L185) and [presetCategories.ts](https://github.com/ActivityWatch/aw-webui/blob/c370522dc7cbd785c27d3a79ce31466092d4ebef/src/util/presetCategories.ts#L45-L95) classify desktop activity deterministically using prioritized regular expressions over `app` and `title` (`select_keys`), resolving conflicts by hierarchy depth and explicit priority. This handles coarse domain routing for known desktop apps and sites, yet requires manual regex maintenance for new or custom apps and cannot inspect visual state inside an application window.

### macOS Accessibility Capture and Academic GUI Grounding

- Screenpipe (`screenpipe/screenpipe`). Inspection of [tree/mod.rs](https://github.com/screenpipe/screenpipe/blob/12a91ed58db1c376e54766a4880a704fa31f3460/crates/screenpipe-a11y/src/tree/mod.rs#L53-L94), [tree/macos.rs](https://github.com/screenpipe/screenpipe/blob/12a91ed58db1c376e54766a4880a704fa31f3460/crates/screenpipe-a11y/src/tree/macos.rs#L21-L970), and [tree/electron_docs.rs](https://github.com/screenpipe/screenpipe/blob/12a91ed58db1c376e54766a4880a704fa31f3460/crates/screenpipe-a11y/src/tree/electron_docs.rs#L1-L99) documents five concrete engineering realities of macOS deterministic UI metadata:
  - Electron and Chromium lazy AX trees: Chromium and Electron apps do not materialize DOM accessibility trees until an assistive-technology attribute (`AXEnhancedUserInterface` or Chromium's narrower `AXManualAccessibility`) is toggled on the target process, followed by an asynchronous settle delay (~150 ms in Screenpipe). Writing `AXEnhancedUserInterface` on an active editable field can disturb text input, so Screenpipe restricts editable focus to `AXManualAccessibility`.
  - Deep trees and IPC latency: Every AX read is synchronous IPC on the target app's main thread. VS Code and Electron terminal content sits ~37 levels deep from the window root; walking a live selection overlay stutters pointer drags.
  - `AXDocument` coverage gap: Cocoa `NSDocument` apps populate `AXDocument` with `file://` URLs, whereas Electron editors (VS Code, Cursor, Obsidian) leave `AXDocument` empty, forcing app-specific disk state resolvers in `electron_docs.rs`.
  - Multi-tier browser URL resolution: Reliable macOS URL extraction requires cascading `AXDocument` on the window, `AXWebArea` -> `AXURL` descent, and browser-specific fallbacks, while excluding password managers and incognito windows (`AXIdentifier` containing `"Incognito"`).
  - Mandatory visual fallback: Games, remote desktops, mirrored devices, custom canvases, and permission-denied processes expose no usable AX tree and must fall back to pixels and OCR.
- Peer-reviewed GUI understanding literature.
  - Rico (Deka et al., UIST 2017) and Enrico (Leiva, Hota, and Oulasvirta, MobileHCI 2020) established screen-topic and component taxonomies from mobile screenshots paired with view hierarchies, while Widget Captioning (Li et al., EMNLP 2020) and Screen2Words (Wang et al., UIST 2021) documented that extracted view hierarchies are noisy, miss unlabeled custom/icon controls, and drift out of sync with rendered pixels, requiring multimodal visual grounding.
  - OSWorld (Xie et al., 2024, arXiv:2404.07972) compared accessibility trees, raw screenshots, and hybrid screenshot + AX tree inputs on real desktop tasks, finding that structured AX trees remove visual ambiguity where exposed, while desktop apps frequently expose incomplete, bloated, or absent trees.
  - OmniParser (Lu et al., 2024, arXiv:2408.00203) demonstrated that pure-vision screen parsing (element detection + OCR + functional captioning) is necessary whenever OS metadata is absent, cross-platform, or mismatched with visual presentation.

## Four-Tier Tag Resolution Model

Prior art and Upshot's empirical corpus support a four-tier allocation of tags rather than a binary deterministic-or-LLM split:

- Tier 1
  - Name: Purely Deterministic Facts
  - Execution Mechanism: Captured directly from OS APIs, file/media headers, Upshot state, Core Image, Vision OCR/barcodes, or regex detectors. Stored outside the LLM taxonomy.
  - Token Cost: `0`
  - Failure Mode if Misallocated: Asking an LLM wastes context window and introduces hallucinations on exact facts (app, URL, dimensions, appearance, edit state, duration).
- Tier 2
  - Name: Guarded Deterministic Short-Circuits
  - Execution Mechanism: Deterministic rule sets the taxonomy answer directly only when a verified high-precision guard holds; otherwise escalates to the LLM.
  - Token Cost: `0` when short-circuited
  - Failure Mode if Misallocated: Hard-coding an unguarded rule (such as browser bundle ID -> `web` or email bundle ID -> `email`) corrupts labels whenever container and depicted content diverge.
- Tier 3
  - Name: Deterministic Priors Passed to LLM
  - Execution Mechanism: Deterministic metadata and non-LLM Vision/AX signals injected into the LLM prompt as explicit, labeled evidence fields.
  - Token Cost: Small prompt budget
  - Failure Mode if Misallocated: Withholding available metadata forces the small on-device VLM to guess from downscaled pixels; hard-locking overrides visual truth.
- Tier 4
  - Name: Irreducibly LLM / VLM Tags
  - Execution Mechanism: Visual-pragmatic, cross-container, layout, state, and temporal synthesis judgments computed by Foundation Models.
  - Token Cost: Full taxonomy call
  - Failure Mode if Misallocated: Rule-based approximations yield severe false positives and false negatives (such as OCR word counting for `error` or `receipt`).

## Draft Taxonomy Audit

### Question-by-question Evaluation of the 9 Draft Questions

- `category` (13 choices)
  - Current Type: `single_choice`
  - Recommended Tier: Tier 3 + Tier 4 (LLM with strong metadata priors; rules only as fallback)
  - Deterministic Signal(s) Available: `bundle_id`, `app_name`, `LSApplicationCategoryType`, `domain`, `url` path, `document_path` extension, `repo_name`, OCR patterns, `VNClassifyImageRequest` (`receipt`, `chart`, `document`, `map`).
  - Why Full Determinism Fails: Container vs. content mismatch: `39.1%` of captures are in Helium browser and `22.7%` in T3 Code; an email app can show a settings overlay (query 43), a receipt email, or an error bar (query 23). OCR word counts produce false positives on documentation discussing errors or pricing.
  - Recommended Handling: Keep in LLM taxonomy. Pass `app_name`, `bundle_id`, `url`/`domain`, `document_path`, `repo_name`, and `LSApplicationCategoryType` as inputs. Retain `CaptureCategoryRules` strictly as offline/declined fallback.
- `platform` (6 choices + `terminal`)
  - Current Type: `single_choice`
  - Recommended Tier: Tier 2 (guarded short-circuits) + Tier 4 (LLM for ambiguous/cropped)
  - Deterministic Signal(s) Available: Terminal `bundle_id` set (9 apps); Simulator (`com.apple.iphonesimulator`) and iPhone Mirroring (`com.apple.ScreenContinuity`) bundle IDs; browser `bundle_id` set; `capture_mode == fullscreen` (always `macos` desktop unless full-screen VM/remote).
  - Why Full Determinism Fails: A browser (`39.1%`) can show a web app (`web`), a raw photo (`none`), or a screenshot of an iOS/macOS app. Preview/Finder/Slack/chat apps can display mobile screenshots (`ios`/`android`) or photos (`none`). Cropped regions inside any app may contain zero UI chrome (`none`).
  - Recommended Handling: Keep in LLM taxonomy. Retain Upshot's existing guarded `terminal` override (`bundle_id` in terminal set AND model != `none`). Add guarded override for Simulator/iPhone Mirroring when window capture or full bounds match device frame (or pass explicit `host_app_kind` hint to LLM so it distinguishes native macOS vs. web vs. mirrored iOS).
- `interface_kind` (8 choices)
  - Current Type: `single_choice`
  - Recommended Tier: Tier 2 (capture-time short-circuits) + Tier 4 (LLM for area/imported/cropped)
  - Deterministic Signal(s) Available: `capture_mode` (`fullscreen`, `window`, `area`, `element`, `scrolling`); `capture_bounds / window_bounds` and `capture_bounds / display_bounds` ratios; `CGWindowLayer` (`kCGPopUpMenuWindowLevelKey`, `kCGMainMenuWindowLevelKey`, `kCGModalPanelWindowLevelKey`, notification owner); `AXSubrole` (`AXDialog`, `AXSystemDialog`, `AXSheet`, `AXPopover`, `AXMenu`).
  - Why Full Determinism Fails: Area selections (`captureArea`) can deliberately frame a whole window, a dialog, a menu, a single panel, a notification banner, a phone screen inside a webpage, or a raw photo. Post-capture crops or imported images lack live capture geometry.
  - Recommended Handling: Persist `capture_mode`, `window_layer`, `ax_window_subrole`, and `window_coverage_ratio` at capture time. Short-circuit deterministically ONLY when unedited (`!hasCrop`) and authoritative: `capture_mode == fullscreen` -> `full_screen`; `AXSubrole in {AXDialog, AXSystemDialog, AXSheet, AXPopover}` on window capture -> `dialog`; elevated menu/notification window layer -> `menu`/`notification`. For area captures, scrolling captures, and imported/cropped files, pass geometry ratios as LLM input and let the VLM decide.
- `screen_purpose` (20 choices)
  - Current Type: `single_choice`
  - Recommended Tier: Tier 3 + Tier 4 (LLM with URL/AX/Vision priors)
  - Deterministic Signal(s) Available: `url` path hints (`/settings`, `/login`, `/search`, `/calendar`, `/pulls`), `window_title`, `bundle_id` (terminal -> `terminal_output`, Calendar -> `calendar`), `AXRole` (`AXSecureTextField` -> `sign_in` hint), `VNClassifyImageRequest` (`dashboard`, `chart`, `calendar`, `diagram`).
  - Why Full Determinism Fails: Nearly all 20 choices depend on visual layout and content state (`empty_state`, `onboarding`, `list` vs. `detail`, `form`, `command_palette`, `trace`, `diagram`, `error_message`, `media_viewer`) that share identical apps, domains, and controls.
  - Recommended Handling: Keep in LLM taxonomy. Pass `url`, `window_title`, `bundle_id`, and `ax_roles` (when available) as structured context. Do not hard-lock from URL or bundle ID (for example, query 5 shows a terminal settings screen whose purpose is `settings` rather than `terminal_output`).
- `components` (18 choices, max 4)
  - Current Type: `multiple_choice`
  - Recommended Tier: Tier 3 + Tier 4 (LLM primary; AX roles and Vision `RecognizeDocumentsRequest` as auxiliary signals)
  - Deterministic Signal(s) Available: When AX is trusted at capture time: `AXOutline`/`AXSplitGroup` (`sidebar`), `AXToolbar` (`toolbar`), `AXTabGroup` (`tab_bar`), `AXSearchField` (`search_field`), `AXTextField`/`AXTextArea` (`text_field`), `AXButton` (`button`), `AXSwitch` (`toggle_switch`), `AXCheckBox` (`checkbox`), `AXPopUpButton`/`AXMenuButton` (`dropdown`), `AXTable` (`table`). Vision `RecognizeDocumentsRequest` detects `tables` and `lists` from pixels.
  - Why Full Determinism Fails: (1) AX is untrusted on `100%` of current local captures (`0` AX reads); (2) Electron/Chromium apps hide DOM AX trees unless `AXManualAccessibility`/`AXEnhancedUserInterface` is forced; (3) `card`, `chart`, `code_block`, `avatar`, `badge`, `calendar_grid`, `node_graph`, and `image_grid` have no reliable macOS `AXRole`; (4) AX reports off-crop or non-prominent elements, whereas the question asks which components are most prominent in the captured image.
  - Recommended Handling: Keep in LLM taxonomy. If Upshot later adds opt-in capture-time AX element sampling clipped to `capture_bounds`, store `ax_roles` as a separate deterministic technical field and optionally supply a compact role list to the LLM; never silently merge unclipped AX roles into visual `components`.
- `framing` (4 choices: `complete`, `cropped_region`, `zoomed_detail`, `cut_off`)
  - Current Type: `single_choice`
  - Recommended Tier: Tier 2 (partial) + Tier 4 (LLM for visual framing defects)
  - Deterministic Signal(s) Available: `capture_mode` (`fullscreen`, `window`, `area`, `element`, `scrolling`), `capture_bounds / window_bounds` ratio, `sourceScale`, `AnnotationDocument` crop state.
  - Why Full Determinism Fails: Capture geometry knows whether the user dragged a sub-window rectangle (`cropped_region`), yet cannot tell whether a full window capture contains text/cards clipped by a viewport (`cut_off`), whether an image shows a browser/editor zoomed to 200% (`zoomed_detail`), or how an imported/third-party image was framed.
  - Recommended Handling: Persist `capture_mode` and `window_coverage_ratio` as separate deterministic provenance fields (Tier 1) and pass them to the LLM. Keep `framing` in the LLM taxonomy for visual `zoomed_detail` and `cut_off` judgments; consider narrowing `framing` to visual quality/crop traits so it does not duplicate `capture_mode`.
- `shows_error`
  - Current Type: `yes_no`
  - Recommended Tier: Tier 4 (LLM; OCR error regex as Tier 3 hint only)
  - Deterministic Signal(s) Available: OCR regex (stack traces, `HTTP 4xx/5xx`, `Exception`, `Fatal`, `Access blocked`), red color share from `CaptureVisualTraits`.
  - Why Full Determinism Fails: High false-positive rate for rules: test output showing `0 errors`, documentation or code defining `Error` types (such as `ScreenshotOutputError`), red notification badges, or red annotation markup (query 26) trigger keyword/color rules without representing an error state.
  - Recommended Handling: Keep in LLM taxonomy. Do not replace with regex.
- `visual_description`
  - Current Type: `text` (40 tokens)
  - Recommended Tier: Tier 4 (LLM only)
  - Deterministic Signal(s) Available: None (beyond structured facts like `appearance` and `colors` already stored separately).
  - Why Full Determinism Fails: Natural-language synthesis of layout, controls, and visual relationships is inherently generative.
  - Recommended Handling: Keep in LLM taxonomy.
- `recording_task`
  - Current Type: `text` (30 tokens, `recording` only)
  - Recommended Tier: Tier 4 (LLM with deterministic recording telemetry as Tier 3 input)
  - Deterministic Signal(s) Available: `transcript`, multi-frame OCR, `duration`, `CaptureManifest.source`, `PointerCaptureFile` (click/keystroke counts and timestamps), active-window change log (if added).
  - Why Full Determinism Fails: Explaining what task a recording demonstrates requires synthesizing intent across frames, UI transitions, and narration.
  - Recommended Handling: Keep in LLM taxonomy. Feed transcript, multi-frame OCR, and deterministic recording telemetry (active app/window sequence, click/keystroke summary) into the prompt.

### Tier 1 Deterministic Fields outside the LLM Taxonomy

The following filterable facets are 100% deterministic from capture metadata, Upshot state, or non-LLM on-device processors and should never consume LLM taxonomy questions or tokens:

- Capture Provenance (Screenshots and Recordings):
  - `media_type` (`screenshot`, `recording`) — already indexed as `kind`.
  - `capture_mode` (`fullscreen`, `window`, `area`, `element`, `scrolling`, `imported`) — available in [AreaCaptureSelection.swift](../../Upshot/AreaCaptureSelection.swift#L6-L13) and [ScreenshotManager.swift](../../Upshot/ScreenshotManager.swift#L146-L151); currently discarded.
  - `app_name`, `bundle_id`, `app_category` (`LSApplicationCategoryType` normalized) — `app_name`/`bundle_id` indexed; `app_category` not yet stored.
  - `window_title`, `window_layer_kind` (`normal`, `floating`, `modal`, `menu`, `notification`, `overlay`), `ax_window_subrole` (`standard_window`, `dialog`, `system_dialog`, `sheet`, `popover`) — `window_title` indexed; layer and AX subrole currently filtered out or unread.
  - `url`, `domain`, `url_path_prefix`, `document_path`, `document_extension`, `repo_name`, `git_branch` — code exists in [CaptureContextProbe.swift](../../Upshot/CaptureContextProbe.swift); currently `0%` populated on local library due to missing AX trust and Electron `AXDocument` limits.
- Geometry and Visual Signal Processing:
  - `pixel_width`, `pixel_height`, `source_scale` (`1x`, `2x`), `orientation` (`landscape`, `portrait`, `square`, `narrow_strip` / `tall_scroll`), `window_coverage_ratio` (`capture_area / window_area`).
  - `appearance` (`dark`, `light`, `mixed`) and `dominant_colors` (hex, 12 named buckets, share) — already computed in [CaptureVisualTraits.swift](../../Upshot/CaptureVisualTraits.swift).
  - `has_text` / `ocr_line_count` / `text_density` (from `CaptureTextLines` boxes) — derivable from existing OCR output.
  - `vision_labels` (`VNClassifyImageRequest` calibrated labels) — already computed in [CaptureVisualTraits.swift](../../Upshot/CaptureVisualTraits.swift#L75-L88).
  - `document_structures` (`has_table`, `has_list`, `has_barcode`, `detected_links`) — deterministically available via Vision `RecognizeDocumentsRequest` and existing [CaptureCodeRecognizer.swift](../../Upshot/CaptureCodeRecognizer.swift).
- Upshot Edit and Privacy State:
  - `has_edits`, `annotation_types` (`arrow`, `line`, `freehand`, `text`, `callout`, `redaction`, `highlighter`, `crop`, `background_preset`) — already stored in [AnnotationDocument.swift](../../Upshot/AnnotationDocument.swift) and [ScreenshotOutputMetadata.swift](../../Upshot/ScreenshotOutputMetadata.swift); solves annotated-screenshot search queries (such as queries 13, 24, and 26) deterministically.
  - `has_sensitive_text` / `sensitive_kinds` (`email`, `api_key`, `payment_card`, `phone`, `jwt`, `secret`) — detector already exists in [SmartRedactionRecognizer.swift](../../Upshot/SmartRedactionRecognizer.swift).
- Recording-Only Technical Telemetry:
  - `duration` and `duration_bucket` (`clip <15s`, `short 15s–2m`, `medium 2m–10m`, `long >10m`).
  - `has_system_audio`, `has_microphone`, `has_camera`, `has_transcript`, `has_pointer_activity`, `has_keystrokes` — already recorded in [RecordingSession.swift](../../Upshot/RecordingSession.swift#L232-L255) and [RecordingPointerEvents.swift](../../Upshot/RecordingPointerEvents.swift#L4-L14).
  - `recording_apps` / `window_switch_count` (deterministic timeline of frontmost app and window changes during recording; currently unrecorded by [ScreenRecordingManager.swift](../../Upshot/ScreenRecordingManager.swift)).

## Proposed Revisions to Capture Taxonomy Spec

The following concrete revisions to [capture_taxonomy.md](../../specs/capture_taxonomy.md) follow directly from this audit and remain unapproved proposals for the parent session:

- Codify the Provenance vs. Depicted Boundary in the Spec. Add a section distinguishing deterministic capture/signal fields (Tier 1, stored directly on the capture record and never queried via Foundation Models) from semantic taxonomy questions (Tier 2–4). Explicitly forbid conflating source container metadata (e.g. browser or image viewer) with depicted content (`platform`, `category`, `screen_purpose`).
- Persist Capture-Time Metadata Before Revising Classification. Extend `ScreenshotHistoryItem`, XMP, and `CaptureSearchRecord` to retain `capture_mode` (`.fullscreen`, `.window`, `.area`, `.element`, `.scrolling`, `.imported`), `capture_bounds` vs. `window_bounds` coverage ratio, `window_layer`, `ax_window_subrole` (when AX is trusted), `annotation_types` from `AnnotationDocument`, and recording manifest flags (`includesSystemAudio`, `includesMicrophone`, `hasCamera`, `hasTranscript`, click/keystroke presence).
- Expand Allowed `inputs` in the Taxonomy File Format. [capture_taxonomy.md](../../specs/capture_taxonomy.md#L35) currently lists `[image, ocr_text, app_name, window_title, url, document_path, repository, transcript]`. Add deterministic structured inputs that improve small-VLM accuracy at minimal token cost: `bundle_id`, `app_category`, `capture_mode`, `window_geometry` (dimensions, orientation, window coverage ratio, window layer/subrole), `appearance`, `has_edits` (with annotation kinds), `vision_labels`, and `recording_telemetry` (duration, audio/camera presence, app-switch sequence).
- Add Explicit Per-Answer Provenance and Precedence. Replace the binary "person or model" source in [capture_taxonomy.md](../../specs/capture_taxonomy.md#L62) with a five-value provenance enum inspired by PhotoPrism's `SrcPriority`: `fallback_rule < model < deterministic_rule < capture_metadata < human`. Re-running a taxonomy revision overwrites `fallback_rule` and `model` answers, refreshes `deterministic_rule` when rules change, and preserves `human` edits.
- Add Optional Guarded Deterministic Short-Circuits per Taxonomy Question. Allow a taxonomy question to declare deterministic resolution rules that short-circuit or post-resolve specific answers only when guard conditions hold (e.g., `capture_mode == fullscreen && !cropped -> interface_kind=full_screen`; `bundle_id in terminal_set && model_platform != none -> platform=terminal`). Keep `category`, `screen_purpose`, `components`, `shows_error`, `visual_description`, and `recording_task` strictly LLM-resolved (with metadata as Tier 3 inputs), because container ambiguity (`61.8%` browser + coding shell) and visual state nuance defeat hard-coded rules.
- Address the Accessibility Capture Coverage Gap Separately from the Taxonomy. Because `url`, `domain`, `document_path`, `repo_name`, and `git_branch` are `0 / 1,149` without AX trust—and because Electron apps omit `AXDocument` and require `AXManualAccessibility` for DOM trees—the taxonomy must treat URL, document path, repository, and AX roles as optional enrichments that degrade cleanly to image + OCR + `app_name` + `window_title`, while tracking AX/browser-URL recovery (e.g. permission onboarding, Electron state-file fallback, or optional browser integration) as an independent capture-pipeline improvement.
