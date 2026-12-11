---
review_status: unreviewed
approval_status: not_approved
implementation_status: not_implemented
---

# Capture Taxonomy

## Purpose

A capture taxonomy is a file of questions that Upshot's on-device Foundation Models model answers for every screenshot and recording. Each answer is stored with the capture, indexed for search, and offered as a filter on the `library search` command and the `search_captures` MCP tool. Upshot ships one default taxonomy. A later release imports user taxonomy files in the Upshot Settings window.

The default taxonomy also replaces the three fixed tag sets in `CaptureLibraryAnalysis.swift`: `CaptureCategory`, `CapturePlatform`, and `CaptureInterfaceKind`. After that change, one mechanism produces every model-assigned tag.

## Model Constraints

These facts come from the macOS 27.2 SDK interface file for Foundation Models and from `SystemLanguageModel.default` on the development Mac, read on 2026-12-11.

- `DynamicGenerationSchema` builds a schema at runtime. `init(name:description:anyOf:)` takes a list of strings and restricts the answer to exactly one of them. `init(arrayOf:minimumElements:maximumElements:)` produces a list with a size limit. `init(type:guides:)` produces a Boolean, a number, or free text.
- `SystemLanguageModel.default.contextSize` is 8,192 tokens, shared by the instructions, the prompt, the attached image, and the answer.
- The model reports the vision capability, so the image is attached to the request.
- The framework returns no token probabilities, so an answer carries no confidence score.
- `GenerationOptions` offers greedy sampling, which returns the same answer for the same input.
- `SystemLanguageModel(adapter:)` is obsolete in macOS 27, so custom adapters are not available.

## File Format

A taxonomy file is YAML or JSON. Both serialize the same data model, and Upshot rejects a file that does not match it, with an error that names the field and the fix.

### Taxonomy Fields

- `id` is a stable lowercase identifier, such as `upshot_default`. Stored answers refer to it.
- `title` is the name shown in the Upshot Settings window.
- `revision` is a positive integer. Upshot asks the questions again for every capture when the revision increases.
- `inputs` lists the capture facts the model receives. The allowed values are `image`, `ocr_text`, `app_name`, `window_title`, `url`, `document_path`, `repository`, and `transcript`. Upshot records `url`, `document_path`, and `repository` in `CaptureSource` today and does not pass them to the model yet.
- `questions` is the list of questions, asked in one model request per capture.

### Question Fields

- `id` is a stable lowercase identifier, unique in the file. Search filters and stored answers use it.
- `question` is the question text the model receives.
- `type` is one of `single_choice`, `multiple_choice`, `yes_no`, or `text`.
- `choices` lists the answers for `single_choice` and `multiple_choice`. Each choice has an `id` and a `definition`. The definition tells the model when the choice applies.
- `maximum_answers` limits a `multiple_choice` answer. The default is 3.
- `applies_to` lists `screenshot`, `recording`, or both. The default is both.
- `ask_when` names another question and the answers that make this question apply. When the condition fails, Upshot stores `not_applicable` and discards the model's answer.
- `maximum_length` limits a `text` answer, in tokens. The default is 40.

Upshot adds an `unclear` choice to every `single_choice` and `multiple_choice` question and an `unclear` answer to every `yes_no` question, so the model is never forced to pick a label the capture does not support.

### Limits

Each limit below keeps a full request inside the 8,192-token context, with room for the image and the OCR text.

- A taxonomy has at most 12 questions.
- A choice question has between 2 and 26 choices.
- A choice definition is at most 30 tokens.
- The rendered question list, with every choice and definition, is at most 2,000 tokens. Upshot rejects a file over the limit and reports its size.

### Storage and Search

- Upshot stores each answer with the taxonomy `id`, the `revision`, the model, the time, and whether a person or the model set it.
- An answer a person sets is kept when the taxonomy is applied again.
- Each choice answer is a filter value written as `question_id=choice_id`, such as `screen_purpose=settings`. The `list_capture_filter_values` MCP tool and the `library filters` command list every value with its capture count.
- Choice ids and `text` answers are added to the full-text index.

## Default Taxonomy

The default taxonomy keeps the existing category, platform, and interface kind tag sets and their definitions, and adds screen purpose, visible components, framing, error state, and description. The screen purpose and component choices come from the wording of the 50 evaluation queries in `.local/semantic_search_evaluation/queries.tsv` and from the screen types and visual traits in Mobbin's published search skill. Upshot still sets the `terminal` platform from the source app's bundle identifier, outside the taxonomy.

```yaml
id: upshot_default
title: Upshot default
revision: 1
inputs: [image, ocr_text, app_name, window_title, url, transcript]
questions:
  - id: category
    question: Which category best describes what the capture shows?
    type: single_choice
    choices:
      - {id: code, definition: "source code, terminals, IDEs, diffs, logs, developer tools"}
      - {id: design, definition: "UI designs, mockups, design tools, icons, typography, layouts"}
      - {id: website, definition: "web pages, landing pages, articles in a browser, search results"}
      - {id: document, definition: "documents, notes, PDFs, wikis, slides, long-form text"}
      - {id: chat, definition: "chat and messaging threads, comments, DMs"}
      - {id: email, definition: "email messages and inboxes"}
      - {id: data, definition: "spreadsheets, tables, charts, dashboards, analytics"}
      - {id: error, definition: "error messages, crash reports, warnings, failed builds, alerts"}
      - {id: receipt, definition: "receipts, invoices, orders, payments, bookings, tickets"}
      - {id: social, definition: "social media posts, profiles and feeds"}
      - {id: media, definition: "photos, video frames, artwork, maps, games"}
      - {id: settings, definition: "settings, preferences, system dialogs, configuration screens"}
      - {id: other, definition: "anything that fits none of the others"}

  - id: platform
    question: Which platform's interface does the image show?
    type: single_choice
    choices:
      - {id: macos, definition: "a Mac app, Mac window, menu bar, sidebar, toolbar, menu or Mac system dialog"}
      - {id: ios, definition: "an iPhone screen, with an iPhone status bar, a home indicator, or a tall narrow phone layout"}
      - {id: ipados, definition: "an iPad screen, with an iPad status bar or iPad layout"}
      - {id: android, definition: "an Android screen, with an Android status bar or navigation bar"}
      - {id: web, definition: "a web page or web app shown in a browser"}
      - {id: none, definition: "no software interface, such as a photo, artwork or a video frame"}

  - id: interface_kind
    question: How much of an interface does the image show?
    type: single_choice
    choices:
      - {id: full_screen, definition: "the whole screen, with the menu bar or several windows"}
      - {id: window, definition: "one whole app or browser window"}
      - {id: panel, definition: "part of a window, such as a sidebar, toolbar, list, card, form or single control"}
      - {id: dialog, definition: "an alert, sheet, modal, popover or permission prompt"}
      - {id: menu, definition: "a menu, dropdown, context menu or command palette"}
      - {id: notification, definition: "a notification, banner or toast"}
      - {id: device_screen, definition: "a phone or tablet screen"}
      - {id: not_interface, definition: "no software interface, such as a photo, artwork or a video frame"}

  - id: screen_purpose
    question: What is the main screen or element in the image for?
    type: single_choice
    ask_when: {question: platform, answers: [macos, ios, ipados, android, web]}
    choices:
      - {id: settings, definition: "settings, preferences or configuration with toggles and options"}
      - {id: form, definition: "fields to fill in, such as a create, edit or credentials form"}
      - {id: sign_in, definition: "a sign-in, sign-up, permission or access screen"}
      - {id: list, definition: "a list or table of items, such as tasks, emails or files"}
      - {id: detail, definition: "one item shown in full, such as a task, profile or record"}
      - {id: search, definition: "a search field or search results"}
      - {id: conversation, definition: "a chat, messaging or comment thread"}
      - {id: email_message, definition: "one email message being read or written"}
      - {id: article, definition: "an article, newsletter, documentation or knowledge page being read"}
      - {id: editor, definition: "a code, text or design editor with content being edited"}
      - {id: terminal_output, definition: "commands and output in a terminal"}
      - {id: dashboard, definition: "an overview of metrics, charts or status"}
      - {id: calendar, definition: "a calendar, schedule or date picker"}
      - {id: diagram, definition: "a graph, node map, flow chart or canvas"}
      - {id: trace, definition: "a log, timeline or run trace of an agent, build or request"}
      - {id: command_palette, definition: "a command palette, quick add or launcher input"}
      - {id: empty_state, definition: "a screen or panel with no content yet and a placeholder message"}
      - {id: error_message, definition: "an error, warning or blocked page"}
      - {id: onboarding, definition: "a welcome, setup or tutorial step"}
      - {id: media_viewer, definition: "a photo, video or document preview"}

  - id: components
    question: Which interface components are most prominent in the image?
    type: multiple_choice
    maximum_answers: 4
    ask_when: {question: platform, answers: [macos, ios, ipados, android, web]}
    choices:
      - {id: sidebar, definition: "a side column of navigation or lists"}
      - {id: toolbar, definition: "a row of icon buttons"}
      - {id: tab_bar, definition: "tabs for switching views"}
      - {id: search_field, definition: "a text field for searching"}
      - {id: text_field, definition: "a text input other than search"}
      - {id: button, definition: "one or more prominent labeled buttons"}
      - {id: toggle_switch, definition: "on and off switches"}
      - {id: checkbox, definition: "checkboxes"}
      - {id: dropdown, definition: "a dropdown, popup button or picker"}
      - {id: table, definition: "rows and columns of data"}
      - {id: card, definition: "content in rounded cards or tiles"}
      - {id: chart, definition: "a bar, line or pie chart"}
      - {id: code_block, definition: "code or monospaced command text"}
      - {id: avatar, definition: "profile pictures or initials avatars"}
      - {id: badge, definition: "small pills, tags, counts or labels"}
      - {id: calendar_grid, definition: "a grid of days or time slots"}
      - {id: node_graph, definition: "nodes joined by lines or curves"}
      - {id: image_grid, definition: "a grid of thumbnails or photos"}

  - id: framing
    question: How is the content framed in the image?
    type: single_choice
    choices:
      - {id: complete, definition: "the content is shown whole at a normal size"}
      - {id: cropped_region, definition: "a deliberate crop of part of the content"}
      - {id: zoomed_detail, definition: "a small detail enlarged, with large text or blur"}
      - {id: cut_off, definition: "content runs off one or more edges"}

  - id: shows_error
    question: Does the image show an error, warning, failure or blocked state?
    type: yes_no

  - id: visual_description
    question: Describe in one sentence how the image looks, naming its layout, main colors and most prominent controls, without quoting long text.
    type: text
    maximum_length: 40

  - id: recording_task
    question: What task does the recording demonstrate or explain?
    type: text
    applies_to: [recording]
    maximum_length: 30
```

## Measurement before Implementation

Before the import in the Upshot Settings window is built, the default taxonomy is measured on the existing 30-capture hand-checked sample. The measurement records, for each question, how many answers match a hand-assigned answer, how many are `unclear`, and the request time per capture. The 50-query search evaluation runs before and after, with the taxonomy answers indexed.
