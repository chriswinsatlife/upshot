---
review_status: unreviewed
approval_status: not_approved
implementation_status: not_implemented
revision_basis: research/screen_interface_taxonomy_design/findings.md, research/deterministic_metadata_vs_llm_tags/findings.md, research/llm_tagging_schema_accuracy/findings.md, research/screenshot_taxonomies_and_question_sets/findings.md
---

# Capture Taxonomy

## Purpose

A capture taxonomy is a file of questions that Upshot's on-device Foundation Models model answers for every screenshot and recording. Each answer is stored with the capture, indexed for search, and offered as a filter on the `library search` command and the `search_captures` MCP tool. Upshot ships one default taxonomy. A later release imports user taxonomy files in the Upshot Settings window.

Tags come from three sources, and the taxonomy covers only the last:

- Capture facts are read from the system or computed in code when the capture is made or analyzed. They are exact, so the model never answers them.
- Rule answers are taxonomy answers that a capture fact settles under a stated condition. The model answers the question whenever the condition does not hold.
- Model answers describe what the image shows. The source app cannot settle them, because a browser or a chat app can display a settings screen, an article, code, a photo, or a picture of a phone.

The default taxonomy replaces the fixed tag sets `CaptureCategory`, `CapturePlatform`, and `CaptureInterfaceKind` in `CaptureLibraryAnalysis.swift`. After that change, one mechanism produces every model-assigned tag.

## Model Constraints

These facts come from the macOS 27.2 SDK interface file for Foundation Models and from `SystemLanguageModel.default` on the development Mac, read on 2026-12-11.

- `DynamicGenerationSchema` builds a schema at runtime. `init(name:description:anyOf:)` restricts an answer to one string from a list. `init(arrayOf:minimumElements:maximumElements:)` produces a list. `init(type:guides:)` produces a Boolean, a number, or free text.
- `SystemLanguageModel.default.contextSize` is 8,192 tokens on the development Mac, shared by the instructions, the prompt, the schema, the attached image, and the answer. Apple's technical note TN3193 still states 4,096 tokens, so Upshot reads the size at runtime.
- `SystemLanguageModel.tokenCount(for:)` measures instructions, prompts, and schemas.
- The model reports the vision capability, so the image is attached to the request.
- The framework returns no token probabilities, so an answer carries no confidence score.
- Apple's guided-generation documentation states that properties are generated in declaration order.
- `GenerationOptions` offers greedy sampling.
- `SystemLanguageModel(adapter:)` is obsolete in macOS 27, so custom adapters are not available.

A restricted answer list guarantees a valid label and does not guarantee a correct one. Sclar and colleagues (2024) found that meaning-preserving changes to prompt format change classification accuracy and do not transfer reliably between models, and Tam and colleagues (2024) found that output-format restrictions help some tasks and hurt others, so every wording choice below is measured on Upshot's own captures.

## Capture Facts

Each field below is stored on the capture record, indexed, and offered as a filter without any model request.

Recorded and indexed today:

- media type, pixel size, capture time, and recording duration
- source app name, bundle identifier, and window title
- URL, domain, document path, repository, and branch, which `CaptureContextProbe.swift` reads only when `AXIsProcessTrusted()` is true; 0 of 1,149 captures in the installed app's `history.json` on 2026-12-11 have a URL
- whether the capture has edits
- OCR text, recording transcript, colors, appearance, and image labels from the Vision framework

Computed by Upshot and discarded today, to be recorded:

- capture mode (`full_screen`, `window`, `area`, `element`, `scrolling`), which `ScreenshotManager.swift` and `AreaCaptureSelection.swift` compute
- capture bounds relative to the captured window and display
- source app kind `terminal_emulator`, from the terminal bundle identifiers in `CapturePlatform.terminalBundleIdentifiers`; this replaces the `terminal` platform, because a terminal is a source app and not a platform
- annotation kinds from the `.upshot` document, such as arrow, text, highlight, and redaction
- recording facts from the capture manifest and pointer file, such as system audio, microphone, camera, clicks, and keystrokes

To be recorded by the device adapters in [Screenshots and Recordings Taken by Agents](screenshots_and_recordings_taken_by_agents.md):

- `device_os`, the operating system of the device that produced the image, read through `adb shell getprop` for `adb exec-out screencap` and phone-harness, and through `xcrun simctl list devices --json` for `xcrun simctl io` and agent-device
- capture mode `device_screen`, when the image is the device's own screen buffer

The URL coverage gap is a capture-pipeline defect separate from the taxonomy. Until it is fixed, the taxonomy works from the image, OCR text, app name, and window title.

## File Format

A taxonomy file is YAML or JSON. Both serialize the same data model. Upshot rejects a file that does not match it, with an error that names the field and the fix.

### Taxonomy Fields

- `id` is a stable lowercase identifier, such as `upshot_default`. Stored answers refer to it.
- `title` is the name shown in the Upshot Settings window.
- `revision` is a positive integer. Upshot asks the questions again for every capture when the revision increases.
- `scope` states what every question describes. The default taxonomy uses the primary interface rule in its own `scope` text.
- `inputs` lists the evidence the model receives, each as a separately labeled part of the prompt. The allowed values are `image`, `ocr_text`, `app_name`, `bundle_identifier`, `window_title`, `url`, `document_path`, `repository`, `capture_mode`, `annotation_kinds`, `transcript`, and `recording_frames`. Upshot marks an input as missing in the prompt when the capture has no value for it.
- `questions` is the list of questions. Their order is the generation order.

### Question Fields

- `id` is a stable lowercase identifier, unique in the file. Search filters and stored answers use it.
- `question` is the question text the model receives.
- `type` is one of `single_choice`, `multiple_choice`, `yes_no`, or `text`.
- `choices` lists the concepts for `single_choice` and `multiple_choice`. Each choice is a record with the fields below.
- `evidence` lists the inputs the question may use. Source app and bundle identifier never settle a question about what the image shows unless a rule says so.
- `applies_to` lists `screenshot`, `recording`, or both. Upshot leaves the question out of the request when it does not apply. The default is both.
- `rules` lists conditions on capture facts that set the answer without the model, each with a stable rule `id`, a `when` condition, and the `answer`.
- `maximum_length` limits a `text` answer, in tokens.

A `multiple_choice` question asks for every listed concept that is clearly visible. It has no maximum, because a cap turns an inventory into a salience judgment with different reference answers.

### Choice Fields

- `id` is the stable stored value.
- `definition` states the observable criteria for the concept.
- `excludes` names the nearest confusable choices and the rule that separates them. It is optional and is sent to the model.
- `aliases` lists search synonyms. They are added to the full-text index and are not sent to the model.
- `implies` lists filter values that are true whenever this choice is true, such as `components=text_field` on a floating label choice. It is optional and is not sent to the model.
- `conflicts_with` lists filter values that cannot be true together with this choice, such as `depicted_platform=android` on a Dynamic Island choice. It is optional, applies in both directions, and is not sent to the model.

- `ruled_out_when` is a condition on capture facts, in the syntax of a rule's `when`, under which the choice cannot be true. A `colorful` choice carries `ruled_out_when: "all colors in [black, white, gray]"`, because the measured colors prove the image has no hue. It is optional and is not sent to the model.

The `implies` and `conflicts_with` fields take filter values written `question_id=choice_id`, or `question_id=yes` and `question_id=no` for a `yes_no` question. Danbooru applies the same implication relationship to post tags, and Hydrus applies it as tag parents. Neither has a conflict relationship. Here, `excludes` is the wording the model reads, and `conflicts_with` is the constraint Upshot checks.

### Consistency

Ahead of the model request, Upshot applies every rule, then the implications of every capture fact and rule answer. It leaves each settled question out of the request. From every remaining question, it removes each choice whose `ruled_out_when` condition holds, and each choice that conflicts with a settled answer, directly or through the choice's own implications. A choice that capture facts prove false is therefore never offered to the model. A capture taken through `adb` on an Android device settles `depicted_platform=android` by rule, so a choice that conflicts with `depicted_platform=android` never reaches the model, and the model cannot produce a contradiction with a fact.

After the model answers, after every human edit, and after any capture fact changes, Upshot applies implications and then checks conflicts.

- Implications are transitive. Upshot adds each implied value that is missing, with source `implication`, the rank of the answer that implied it, and that answer's filter value. An implied value sets a `multiple_choice` question with an empty list, `unclear`, or `not_applicable` state to `answered`.
- An implied value that differs from the existing answer to a `single_choice` or `yes_no` question is a conflict.
- In a conflict between answers of different rank, which arises when a human edit contradicts an earlier answer, the lower-ranked answer is removed. A removed `single_choice` or `yes_no` answer becomes `unclear`. A removed `multiple_choice` concept leaves the list, and the list becomes empty when it was the only concept. Upshot records the conflict with both values and the rule that settled it.
- A conflict between answers of the same rank arises only when no capture fact or rule settles either side, such as a Mac screenshot of a photo of a phone. Upshot keeps both, marks each as contradicted, and records the conflict. Contradicted answers stay searchable. The `list_capture_filter_values` MCP tool and the `library filters` command report the number of contradicted captures for each value.

Import validation rejects a taxonomy file in which implications form a loop, an `implies` or `conflicts_with` value names an unknown question or choice, a `ruled_out_when` or rule condition names an unknown capture fact, a choice implies two different values for one `single_choice` or `yes_no` question, or a chain of implications leads to a value that conflicts with its starting choice. Danbooru and Hydrus both reject implication loops.

### Answer States

Every question has these states, and Upshot keeps them distinct in storage and search:

- `answered` with a value, or with a list for `multiple_choice`
- `unclear`, when the question applies and the evidence cannot settle it
- `not_applicable`, when the question does not apply to the capture, such as screen purpose for a photo
- `other`, when the evidence supports a concept outside the choice list
- an empty list for `multiple_choice`, when the question applies and none of the listed concepts is visible
- `failed`, recorded by Upshot when the model is unavailable, refuses, errors, or the request exceeds the context; the model never produces this state

Upshot compiles a `single_choice` question to one restricted string that includes `unclear`, `not_applicable`, and `other`. A `yes_no` question compiles to `yes`, `no`, `unclear`, or `not_applicable`. A `multiple_choice` question compiles to a state string followed by a list, and Upshot discards the list when the state is not `answered`. A `text` question compiles to optional text.

### Request Size

Before accepting a taxonomy, Upshot measures the instructions, the prompt, and the compiled schema with `tokenCount(for:)` and rejects a taxonomy whose request leaves less than the measured image and answer allowance inside `contextSize`. The allowance is measured on the development Mac during the evaluation below. No fixed limit on questions, choices, or definition length applies, because the published work establishes none as an accuracy optimum.

### Storage and Search

- Upshot stores each answer with its state, the taxonomy `id` and `revision`, the time, and its source.
- Sources rank `human`, `capture_metadata`, `rule`, `model`, and `fallback_rule`, highest first. An `implication` answer takes the rank of the answer that implied it. A lower source never replaces a higher one. Applying a new revision replaces `model` and `fallback_rule` answers, recomputes `rule` and `implication` answers, and keeps `human` answers.
- A rule answer stores the rule `id`. An implication answer stores the filter value that implied it.
- A conflict record stores both filter values, their sources, and whether rank settled it or both answers were marked as contradicted.
- Each choice answer is a filter value written as `question_id=choice_id`, such as `screen_purpose=settings`. The `list_capture_filter_values` MCP tool and the `library filters` command list every value with its capture count, including `unclear` and `failed`.
- Choice ids, aliases, and `text` answers are added to the full-text index.

## Default Taxonomy

The default taxonomy separates the dimensions that the published screen datasets keep apart: depicted platform, presentation, layout, components, state, and purpose. Enrico separates app category from screen topic. CLAY merges labels that a still image cannot distinguish. WAI-ARIA keeps element state apart from element role. Screen2Words keeps a functional summary apart from a visual description. The screen purpose and component choices come from the Enrico screen topics, the Rico and iPhone Screen Recognition component types, and the wording of the 50 evaluation queries in `.local/semantic_search_evaluation/queries.tsv`.

The existing `category` choices stay unchanged, with a precedence rule, because the Upshot library window groups captures by them. The step 2 filters `--platform web` and `--interface-kind` change meaning under this taxonomy: web becomes the `web_content` question, and interface kind splits into the `capture_mode` fact and the `presentation` question.

```yaml
id: upshot_default
title: Upshot default
revision: 1
scope: >-
  Every question describes the primary interface: the foreground dialog, menu, popover, or notification when one is open,
  and otherwise the largest interface in the image. A picture of a phone or another screen inside the image counts as an
  interface when it fills most of the image.
inputs: [image, ocr_text, app_name, bundle_identifier, window_title, url, document_path, repository, capture_mode, annotation_kinds, transcript, recording_frames]
questions:
  - id: visual_description
    question: Describe in one sentence how the image looks, naming its layout, main colors and most prominent controls, without quoting long text.
    type: text
    evidence: [image]
    maximum_length: 40

  - id: interface_present
    question: Does the image show a software interface?
    type: yes_no
    evidence: [image, ocr_text]

  - id: depicted_platform
    question: Which operating system's interface does the primary interface show?
    type: single_choice
    evidence: [image]
    rules:
      - {id: iphone_mirroring_window, when: "bundle_identifier = com.apple.ScreenContinuity and capture_mode = window", answer: ios}
      - {id: android_device_capture, when: "device_os = android and capture_mode = device_screen", answer: android}
      - {id: ios_device_capture, when: "device_os = ios and capture_mode = device_screen", answer: ios}
      - {id: ipados_device_capture, when: "device_os = ipados and capture_mode = device_screen", answer: ipados}
    choices:
      - {id: macos, definition: "Mac window controls, a Mac menu bar, or Mac sidebars, toolbars, menus or dialogs are visible"}
      - {id: ios, definition: "an iPhone status bar, home indicator, or iPhone screen layout is visible", excludes: "text that mentions iOS is not evidence"}
      - {id: ipados, definition: "an iPad status bar or iPad screen layout is visible"}
      - {id: android, definition: "an Android status bar or navigation bar is visible"}

  - id: web_content
    question: Is the primary interface a web page or web app shown in a browser?
    type: yes_no
    evidence: [image, ocr_text, url]

  - id: presentation
    question: How is the primary interface presented?
    type: single_choice
    evidence: [image, capture_mode]
    rules:
      - {id: iphone_mirroring_window, when: "bundle_identifier = com.apple.ScreenContinuity and capture_mode = window", answer: device_screen}
      - {id: device_screen_capture, when: "capture_mode = device_screen", answer: device_screen}
    choices:
      - {id: window, definition: "the content of an app or browser window, with no overlay in front"}
      - {id: dialog, definition: "an alert, sheet or modal in front of other content"}
      - {id: popover, definition: "a small floating panel attached to a control"}
      - {id: menu, definition: "a menu, dropdown list, context menu or command palette"}
      - {id: notification, definition: "a notification banner or toast"}
      - {id: device_screen, definition: "a whole phone or tablet screen", conflicts_with: [depicted_platform=macos]}

  - id: layout
    question: What is the layout of the primary interface?
    type: single_choice
    evidence: [image]
    choices:
      - {id: single_column, definition: "one main column of content"}
      - {id: sidebar_and_content, definition: "a navigation sidebar beside one content area", implies: [components=sidebar]}
      - {id: list_and_detail, definition: "a list of items beside the selected item's content"}
      - {id: multi_column, definition: "three or more side-by-side panes"}
      - {id: grid, definition: "a grid of cards, tiles or thumbnails"}
      - {id: canvas, definition: "a free-form canvas, map, graph or drawing area"}

  - id: components
    question: Which of these interface components are clearly visible?
    type: multiple_choice
    evidence: [image]
    choices:
      - {id: sidebar, definition: "a side column of navigation or lists"}
      - {id: toolbar, definition: "a row of icon buttons"}
      - {id: tab_bar, definition: "tabs for switching views"}
      - {id: search_field, definition: "a text field for searching, often with a magnifier icon"}
      - {id: text_field, definition: "a text input other than search"}
      - {id: button, definition: "a labeled push button"}
      - {id: toggle_switch, definition: "an on and off switch"}
      - {id: checkbox, definition: "a checkbox"}
      - {id: dropdown, definition: "a popup button, dropdown or picker"}
      - {id: table, definition: "rows and columns of data"}
      - {id: card, definition: "content in a bordered or rounded card or tile"}
      - {id: chart, definition: "a bar, line or pie chart"}
      - {id: code_block, definition: "code or monospaced command text"}
      - {id: avatar, definition: "a profile picture or initials avatar"}
      - {id: badge, definition: "a small pill, tag, count or status label"}
      - {id: calendar_grid, definition: "a grid of days or time slots"}
      - {id: node_graph, definition: "nodes joined by lines or curves"}
      - {id: image_thumbnail, definition: "a photo or image thumbnail"}

  - id: screen_state
    question: Which of these states does the primary interface display?
    type: multiple_choice
    evidence: [image, ocr_text]
    choices:
      - {id: error, definition: "the interface reports a failure that happened, such as a failed request, crash or blocked access", excludes: "documentation, code or logs that only mention errors"}
      - {id: warning, definition: "the interface shows a caution that did not stop the task"}
      - {id: empty, definition: "a view with no items yet and a placeholder message"}
      - {id: loading, definition: "a spinner, progress bar or skeleton placeholders"}

  - id: screen_purpose
    question: What task is the primary interface for?
    type: single_choice
    evidence: [image, ocr_text, window_title, url]
    choices:
      - {id: settings, definition: "changing preferences or configuration"}
      - {id: sign_in, definition: "signing in, signing up or granting access"}
      - {id: data_entry, definition: "filling in fields to create or edit something"}
      - {id: browsing, definition: "scanning a list, table or grid of items"}
      - {id: item_detail, definition: "viewing one item in full, such as a task, record or profile"}
      - {id: search, definition: "entering a search or reviewing search results"}
      - {id: messaging, definition: "reading or writing chat messages or comments"}
      - {id: email, definition: "reading or writing an email"}
      - {id: reading, definition: "reading an article, document, newsletter or knowledge page"}
      - {id: editing, definition: "editing code, text or a design"}
      - {id: command_line, definition: "running commands and reading their output"}
      - {id: monitoring, definition: "watching metrics, status or a dashboard"}
      - {id: scheduling, definition: "viewing or arranging events on a calendar"}
      - {id: diagramming, definition: "working with a graph, flow chart or canvas"}
      - {id: tracing, definition: "inspecting a log, timeline or run trace"}
      - {id: launching, definition: "a command palette, launcher or quick add input"}
      - {id: onboarding, definition: "a welcome, setup or tutorial step"}
      - {id: media_viewing, definition: "viewing a photo, video or file preview"}

  - id: category
    question: Which category best describes the subject of the capture?
    type: single_choice
    evidence: [image, ocr_text, app_name, window_title, url]
    choices:
      - {id: code, definition: "source code, terminals, IDEs, diffs, logs, developer tools"}
      - {id: design, definition: "UI designs, mockups, design tools, icons, typography, layouts"}
      - {id: website, definition: "web pages, landing pages and search results that fit no more specific category"}
      - {id: document, definition: "documents, notes, PDFs, wikis, slides, long-form text"}
      - {id: chat, definition: "chat and messaging threads, comments, DMs"}
      - {id: email, definition: "email messages and inboxes"}
      - {id: data, definition: "spreadsheets, tables, charts, dashboards, analytics"}
      - {id: error, definition: "a capture whose main subject is a failure, such as a crash report, failed build or blocked page"}
      - {id: receipt, definition: "receipts, invoices, orders, payments, bookings, tickets"}
      - {id: social, definition: "social media posts, profiles and feeds"}
      - {id: media, definition: "photos, video frames, artwork, maps, games"}
      - {id: settings, definition: "settings, preferences, system dialogs, configuration screens"}

  - id: framing
    question: How does the image frame its content?
    type: single_choice
    evidence: [image, capture_mode]
    choices:
      - {id: complete, definition: "the content is shown whole at a normal size"}
      - {id: cut_off, definition: "text or controls are clipped at one or more edges of the image"}
      - {id: magnified, definition: "a small area shown enlarged, with oversized text or visible blur"}

  - id: recording_task
    question: What task does the recording demonstrate or explain, judged from its frames and narration?
    type: text
    applies_to: [recording]
    evidence: [recording_frames, transcript, ocr_text]
    maximum_length: 30
```

Because every question now has the `other` state, the `category` question drops its `other` choice. The `website` and `error` definitions hold the precedence rule. A specific subject wins over the medium, and `error` applies only when the failure is the subject.

## Evaluation before Implementation

Before the import in the Upshot Settings window is built, the default taxonomy is measured on a reference set.

Reference set:

- Captures come from a copy of the Upshot history in Upshot Dev, the test arrangement the human user approved for this work.
- The sample is stratified by source app in proportion to each app's share of the history, with added captures for the boundary cases each `excludes` field names. Captures from the same app session go to the same partition.
- The sample splits into a development set for wording changes and a held-out set used once for the final measurement.
- Each capture is labeled for every question from the image and its capture facts, without seeing any model answer. Disagreements are resolved against the definitions, and unresolved ambiguity is recorded separately from model error.
- Every choice has at least 10 reference examples across both sets, or the report marks it under-supported.

Measurements:

- accuracy and confusion pairs per `single_choice` question
- precision and recall per concept for `multiple_choice` questions
- the rate of `unclear`, `not_applicable`, `other`, empty lists, and `failed`, per question
- for each declared conflict, the rate of same-rank contradictions and the side the reference answer supports
- for each declared implication, the share of implied answers the reference answers confirm
- for each `ruled_out_when` condition and each conflict with a settled answer, the number of choices removed before the request, and the share of reference answers that a removed choice would have matched, which must be zero
- request tokens and time per capture
- the 50-query search evaluation before and after, with taxonomy answers indexed

Comparisons:

- one request per capture against requests grouped by dimension
- `visual_description` generated first against generated last
- greedy sampling against the default sampling
- `recording_task` from one frame against several frames with the transcript
- marking same-rank contradictions against asking the model once more, with both conflicting values stated, and keeping the second answer
