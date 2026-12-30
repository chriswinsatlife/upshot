---
review_status: unreviewed
approval_status: not_approved
---

# Development

## Build

Upshot builds with `xcodebuild` and the Xcode 27.2 toolchain. The deployment target is macOS 26.0, and there is no test target. Only `scripts/release.sh` builds the bundle identifier `co.chrisyork.upshot`, by passing `UPSHOT_BUNDLE_IDENTIFIER=co.chrisyork.upshot`. Every other build uses `co.chrisyork.upshot.dev`, so a locally built copy never replaces the Screen Recording, Microphone, Camera, or Accessibility grants of the installed app.

```bash
xcodebuild build -project Upshot.xcodeproj -scheme Upshot -configuration Release -destination "platform=macOS"
```

The project also has an `Upshot Dev` scheme, which builds `Upshot Dev.app` with the bundle identifier `co.chrisyork.upshot.dev`, and an `Upshot Demo` scheme, which builds the regular app and launches it with `--demo-mode`. Use the `Upshot` scheme.

## Swift Concurrency

The target sets `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, so every type is main-actor isolated unless it is marked `nonisolated`. It also sets `SWIFT_APPROACHABLE_CONCURRENCY = YES` and `SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY = YES`, so an import in one file does not make a module visible in another.

## Architecture

All source is in `Upshot/`, with the drawing engine in `Upshot/Engine/`.

- App entry: `UpshotApp.swift` creates the menu bar extra, Settings, and editor windows. The app runs as a menu bar app (`LSUIElement = YES`) and switches to a regular activation policy while Library, Settings, or editor windows are open.
- Shortcuts and automation: `CaptureHotkeys.swift` defines every user action in `CaptureHotkeyAction`, with its title, `upshot://` route, and optional default shortcut. The defaults are Option-1 fullscreen, Option-2 window, Option-3 area, Option-4 recording, Option-5 Capture Text, and Command-Shift-5 All-In-One. Command-Shift-5 is also the default macOS Screenshot toolbar shortcut, which can be turned off in System Settings, Keyboard, Keyboard Shortcuts, Screenshots. When Upshot cannot register a shortcut, the failure appears next to that shortcut in Settings. `AutomationActions.swift` executes actions for shortcuts, the menu, `AutomationURLRouter.swift`, and the `upshot` command-line tool in `AutomationCommandLine.swift`.
- Capture: `CaptureCoordinator.swift` drives every capture. Area, element, All-In-One, and scrolling captures use Upshot's own selector in `AreaCaptureSelection.swift`, which streams each display with ScreenCaptureKit while its overlay is open. With Freeze screen during selection on, the selector instead captures each display before its overlay appears or takes keyboard focus, so an open menu, the Dock, and hover states stay in the image the selection uses. Capture Text always uses the streaming selector and ignores Freeze screen during selection. It copies the recognized text to the clipboard, shows a notice, plays the two-note sound synthesized in `CaptureTextSound.swift` instead of the screenshot sound, and never adds a capture to history or Quick Access. `ScreenshotOutputService.swift` applies the optional screenshot output settings before a capture enters history.
- Quick Access: `CaptureShelf.swift`, `CaptureShelfPresenter.swift`, and `CaptureShelfCard.swift` show recent captures in a panel at the screen edge.
- Annotation: `AnnotationEditorModel.swift`, `AnnotationCanvas.swift`, and `AnnotationRenderer.swift`. Annotation positions and sizes are normalized to 0 through 1 relative to the source image; only the renderer and the canvas convert to pixels.
- Library: `CaptureLibraryView.swift` and `CaptureLibraryModel.swift`. `CaptureLibraryIndex.swift` and `CaptureLibraryAnalyzer.swift` analyze each capture on device with Vision text recognition, a feature print for Similar, and a category. The index lives in `Application Support/Upshot/Library Index`; raising `CaptureAnalysis.currentVersion` re-indexes every capture.
- Recording: `ScreenRecordingManager.swift` records, and the Studio editor in `RecordingStudioModel.swift` and `RecordingStudioExporter.swift` edits and exports.
- MCP server: `AgentRelay.swift`, `AgentServer.swift`, `AgentTools.swift`, `AgentToolHandlers.swift`, `AgentCaptureHandlers.swift`, and `AgentResources.swift` let MCP clients take screenshots, start and stop recordings, list, search, and read captures, and edit and export recordings. Clients launch the app executable with `--mcp`, which relays JSON-RPC to the socket `Application Support/Upshot/agent.sock`. The server is enabled in Settings, CLI & MCP. `AgentTools.definitions` lists every tool with its arguments.
- Summaries: `SummarySettingsSection.swift` is the Summaries section in Cloud settings, and `SummarySettingsStore.swift` keeps its values in user defaults and the API keys in Keychain. `SummaryProvider.swift` lists the providers, their addresses, and their default models. `SummaryModelClient.swift` sends requests: Chat Completions for OpenAI, Google, Cloudflare, Vercel, OpenRouter, LM Studio, and custom servers; Messages for Anthropic; `/api/chat` for Ollama, because its Chat Completions endpoint cannot set the context length; and Foundation Models for Apple Intelligence. `RecordingSummaryWriter.swift` splits transcripts that exceed a local model's context length, and `RecordingSummaryUploader.swift` runs after the other share sidecars.
- CLI: `AutomationCommandLine.swift` parses `upshot` commands and sends each one over the same socket. [Command-Line Tool](cli.md) lists the commands.
- Capture context and search: `CaptureContextProbe.swift` reads the URL, document path, and git repository of the captured window. `ScreenshotMetadataWriter.swift` writes them into the image as XMP and Spotlight attributes and removes them before upload. `CaptureSearchDatabase.swift` keeps the SQLite FTS5 search index, and `CaptureMarkdownMirror.swift` writes the Markdown copies. [Command-Line Tool](cli.md) describes the fields.

## Summary Provider Check

`scripts/check-summary-providers.swift` replaces the network with scripted replies and checks the address, headers, and body sent to every provider, error messages, model lists, and long transcripts. Pass source files that contain no `@main` entry point:

```bash
xcrun swiftc -parse-as-library -swift-version 6 -default-isolation MainActor \
  -enable-upcoming-feature NonisolatedNonsendingByDefault -target arm64-apple-macosx26.0 \
  Upshot/SummaryProvider.swift Upshot/SummaryModelClient.swift Upshot/RecordingSummaryWriter.swift \
  Upshot/RecordingSummaryPrompt.swift Upshot/AppLog.swift Upshot/CrashLogWriter.swift \
  Upshot/ProcessBreadcrumbStore.swift Upshot/CrashDiagnostics.swift scripts/check-summary-providers.swift \
  -o /tmp/upshot-summary-provider-check
/tmp/upshot-summary-provider-check
```

## Conventions

- Apple frameworks plus three Swift packages: Sparkle for updates, DockProgress for Dock icon progress, and Yams for the YAML configuration file.
- State uses the Observation framework's `@Observable`.
- The App Sandbox is off and the hardened runtime is on; do not add sandbox entitlements.
- `MallocLargeCache=0` is set in `Info.plist` to limit retained heap memory.

## Hot Reload

The macOS hot-reload mode has recorded build, launch, visible reload, compilation-failure, and recovery evidence from a NoMac Mac running macOS 26.6.2 and Xcode 27.2. Independent review remains pending.

The “General” pane in “Settings” changed the `SettingsGeneralPane.swift` label from “Play sounds” to “Play sounds (hot reload)” in the existing process. The waiter recorded 0.863 seconds from source write to reload, with a 597 ms reload event duration. The toggle remained off after being changed through the interface before the source edit. An intentional undefined symbol returned exit status 1 with its source location while the last successful interface remained visible. Restoring the original source reloaded in 1.165 seconds, with a 495 ms event duration, and restored the original label. Process identity and start time remained unchanged throughout. Captures, compiler activity logs, console output, waiter results, and process records are retained in `.local/nomac_upshot_runtime/evidence/`.

A separate normal `Debug Dev` build completed and launched without hot-reload environment variables. Its process memory map and linked libraries contained no MacOSHotReload or InjectionLite image, and its console contained no watcher startup message. Visible runtime evidence covers the “General” pane in “Settings”; the other application surfaces still require their own visible reload verification.

Run the following commands on the assigned macOS build host, from the repository root:

```bash
scripts/macos_hot_reload.sh build
scripts/macos_hot_reload.sh launch
```

The build command selects `Upshot Dev` with the `Debug Dev` configuration and keeps `co.chrisyork.upshot.dev`. The regular installed Upshot remains separate. Build output, result bundles, compiler activity logs, process identity, and reload events remain in `.local/macos_hot_reload/`. A separate package builds the injected InjectionLite dynamic library; the application target does not link InjectionLite.

The hot-reload build alone enables interposable symbols, frontend command logging, single-file compilation, and the `HOT_RELOAD` compilation condition. The hot-reload build disables the compilation cache, debug dylib, and hardened runtime, then signs the development bundle ad hoc. Regular build and release settings remain unchanged.

The launcher supplies `DYLD_INSERT_LIBRARIES`, watches the compiled `Upshot/` source tree, supplies the exact build activity log, and primes the initial event stream before returning. Package source changes require a rebuild. The launcher refuses to replace an Upshot Dev process outside the current hot-reload session.

Capture the timestamp before saving a Swift edit:

```bash
written_after="$(bun -e 'console.log(Date.now() / 1000)')"
```

After saving the edit, wait for the edited source's reload:

```bash
scripts/macos_hot_reload.sh wait --written-after "$written_after" --file Upshot/SettingsView.swift
```

The wait command emits JSON and exits with zero for a reload, one for compilation failure, and two for timeout or invalid arguments. Pass a separate `--file` argument for each edited source. Files with duplicate basenames must be reloaded separately. Compilation success alone does not satisfy the waiter.

Injection notifications recreate the menu bar, Library, annotation editor, recording editor, Settings, and Quick Access SwiftUI root views in the running process. View-local state resets during a reload; shared model instances remain alive. AppKit views receive layout and drawing invalidation. Other SwiftUI panels reflect changed method bodies when reopened. Reload does not establish that a changed interface rendered; inspect the visible result separately.

Use method-body edits for hot reload. Rebuild after changing stored properties, signatures, enum cases, generic structure, package manifests, assets, or target settings. Stop the development process with `scripts/macos_hot_reload.sh stop`. Build again with `scripts/macos_hot_reload.sh build` before starting another hot-reload session after structural edits.

Use the normal Build command for delivery verification and the existing release procedure when a release is authorized.
