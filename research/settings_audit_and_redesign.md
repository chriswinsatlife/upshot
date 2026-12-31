---
review_status: unreviewed
approval_status: not_approved
authored_by: agent
document_type: audit_and_redesign
---

# Upshot Settings Audit and Redesign

## Prior Art Studied

Source code and interface patterns were inspected across eight open-source applications exceeding 1,000 GitHub stars plus six Apple Human Interface Guidelines documents covering settings, pop-up buttons, combo boxes, text fields, lists, and sidebars.

- VoiceInk (`Beingpax/VoiceInk`, 7,481 stars, SwiftUI macOS) separates AI model and provider management into a dedicated sidebar tab outside general preferences. It uses an AppKit pop-up button sized to the active selection with provider sections and curated built-in models. An explicit "Other Model…" item reveals a conditional model identifier text field, and per-provider Keychain storage retains verified state across provider switches.
- Sidekick (`johnbean393/Sidekick`, 3,325 stars, SwiftUI macOS) places remote model settings inside a dedicated "Inference" tab using macOS grouped form sections, dimmed minimize and maximize window controls, and a menu dropdown for model selection paired with custom model management.
- Enchanted (`gluonfield/enchanted`, 6,032 stars, SwiftUI macOS) uses a SwiftUI grouped form with a standard `Picker` for model selection rather than a bare free-text input.
- Ollamac (`kevinhermawan/Ollamac`, 1,898 stars, SwiftUI macOS) uses a standard SwiftUI `Picker` paired with an explicit "Refresh" button that swaps to a small progress indicator while loading models from the local server.
- Chatbox (`chatboxai/chatbox`, 42,918 stars, Electron and TypeScript) separates "Model Provider" and "Default Models" under a "Models" settings group. It stores per-provider credentials in an isolated map, populates curated newest-first models before an API key is entered, and supports fetching live models alongside adding custom model identifiers.
- Cherry Studio (`CherryHQ/cherry-studio`, 55,008 stars, Electron and TypeScript) isolates provider credentials per provider in an encrypted vault and fetches Google models with the `x-goog-api-key` header instead of query parameters. It fetches Anthropic models with `x-api-key` and `anthropic-version`, tries LM Studio native model metadata before falling back to OpenAI-compatible listing, and separates text models from audio, realtime, and embedding models.
- Jan (`janhq/jan`, 46,993 stars, Tauri and Rust) stores per-provider API keys in the operating-system keyring and ships curated default models before keys are configured. It filters out OpenAI fine-tuned and non-chat models, sorting OpenAI and Anthropic models newest-first by creation timestamp and Gemini models by version number.
- Cap (`CapSoftware/Cap`, 27,363 stars, Rust GPUI macOS) keeps cloud storage strictly separate from AI and transcription tabs and never links a macOS settings button to a GitHub repository README.

## Defects Found Across Upshot Settings

### Window and Sidebar

- `SettingsWindowController` enabled the minimize and zoom buttons and kept a static window title, contradicting Apple Human Interface Guidelines for macOS settings windows.
- `SettingsNavigation` did not persist the last viewed pane across launches.
- `SettingsView` placed the required "Permission Needed" action at the bottom of the sidebar where window repositioning can hide it, contradicting Apple Human Interface Guidelines for sidebars.
- `SettingsView` lacked a dedicated "AI" tab and placed LLM configuration inside the "Cloud" tab.

### Cloud Pane

- `CloudSettingsPane` displayed a top-level "Worker" row with an "Open Setup Guide" button linking to a private GitHub repository README, followed by a duplicate "Setup Guide" disclosure group referencing that button.
- `CloudSettingsPane` embedded `SummarySettingsSection` inside Cloudflare Worker settings.
- `CloudSettingsPane` used a possessive pronoun in "Paste your token" and linked update notices to GitHub.

### AI Settings and Vendor Model Listing

- `SummarySettingsSection` used a bare `TextField` with `textInputSuggestions` capped at 12 items and no visible dropdown control. When a default or saved model name was present in the field, filtering produced zero suggestions until the user deleted the text.
- `SummaryModelClient` sorted all models alphabetically without excluding OpenAI fine-tuned `ft:` identifiers, causing fine-tuned models to fill the entire 12-item suggestion list ahead of standard chat models.
- OpenAI, Anthropic, Google, and Cloudflare returned empty model lists before an API key was entered because no curated vendor model lists existed.
- Google model listing lacked `supportedGenerationMethods` filtering via the `v1beta/models` endpoint with `x-goog-api-key`.
- `SummarySettingsSection` held a single ephemeral connection status cleared on every configuration change and reused the same `SecureField` view identity across provider switches, resetting verified status to "Not verified" whenever switching providers.

### General and Shortcuts Panes

- `SettingsPermissions` described Microphone access as transcribing captions rather than generating transcripts.
- `CaptureHotkeys` named settings shortcut routes after outdated tab names rather than exact sidebar titles and lacked a route for AI settings.

### Capture and Advanced Panes

- `SettingsQuickAccessPane` split behavior rows across an unlabeled orphan section below "Behavior".
- `ScreenshotOutputSettingsSection` left two sections unlabeled below "Output", and `SettingsScreenshotsPane` gave the manual desktop-icon button an ambiguous "Hide" or "Show" label next to the capture toggle.
- `AfterCaptureSettingsSection` retained unreachable dead code and rendered an unstyled `Toggle` for recordings instead of the shared toggle style used by screenshots.
- `LiveRecordingSettingsSection` repeated "General" as a section heading inside "Screen Recording" and isolated "Record typed keys" in a one-row "Keystrokes" section.
- `RecordingExportOptions` rendered custom resolution validation text without caption font or critical foreground styling.
- `AnnotationEditorSettingsSection` used non-idiomatic "Inverse arrow direction" phrasing.
- `SettingsMCPPane` used frame-dependent second-person possessive wording in CLI footer text.
- `CaptureHistorySettingsSection` placed "Open Capture History" on an unlabeled row instead of matching the labeled "Open Library" row in "Screen Recording".

## Implemented Redesign

- Dedicated "AI" pane in `Upshot/SettingsAIPane.swift` separated from "Cloud" and reachable via the "AI" sidebar tab, settings search, and `upshot://settings/ai`.
- Native macOS pop-up menu `Picker` for models populated immediately from curated newest-first models per vendor, updated from live vendor model endpoints with an explicit refresh button and spinner, and offering an explicit "Custom Model…" menu item that reveals a conditional "Model ID" text field.
- Vendor model listing in `Upshot/SummaryModelClient.swift` excludes OpenAI `ft:` fine-tuned models and non-chat modalities. It queries Google `v1beta/models` with `x-goog-api-key` and `generateContent` filtering, queries LM Studio native model metadata with OpenAI-compatible fallback, and sorts newest-first with curated models prioritized above dated snapshots.
- Per-provider credential and verification persistence in `Upshot/SummarySettingsStore.swift` keeps every provider API key in Keychain, persists a SHA-256 credential fingerprint per verified provider and cached fetched models per provider, assigns provider-scoped SwiftUI view identity to credential fields, and exposes a "Saved API Keys" section for one-click switching and removal.
- Streamlined `CloudSettingsPane` with zero GitHub link buttons, zero duplicate setup guide disclosure, and zero AI settings.
- Standardized window chrome, persisted tab selection, top-mounted missing-permission alert, exact tab names in shortcuts, unified after-capture toggle rows, labeled sections across all panes, and cleaned interface copy.
