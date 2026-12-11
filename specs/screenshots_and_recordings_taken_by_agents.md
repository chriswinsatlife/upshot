---
review_status: unreviewed
approval_status: not_approved
implementation_status: not_implemented
related_specs: specs/capture_taxonomy.md
related_research: research/deterministic_metadata_vs_llm_tags/findings.md, research/screen_interface_taxonomy_design/findings.md, research/agent_design_reference_and_curated_context_search/findings.md
---

# Screenshots and Recordings Taken by Agents

## Purpose

Coding agents take most screenshots and screen recordings, through whichever automation tool they use at the time, such as agent-browser, agent-desktop, agent-device, phone-harness, Playwright, `screencapture`, `xcrun simctl`, or `adb`. Upshot stores the captures worth keeping as design references, records their metadata, enriches them, and makes them searchable by agents in milliseconds.

## Requirements

- Upshot supports every class of capture tool, platform, metadata source, technology, and taxonomy. Tools, libraries, and taxonomies mentioned in this spec are examples of a class.
- No part of Upshot depends on one capture tool continuing to exist. Replacing a capture tool means adding an adapter.
- Metadata is read automatically wherever code can read it, such as the app name, window title, page URL and title, JSON-LD, device, date, and light or dark appearance. Data that exists only while the target is open is read at capture time. Data that the file or the stored record still holds, such as colours or how the capture was taken, is derived afterward.
- The capturing agent can add what only it knows, such as the subject's name, a short description, and the reason for keeping the capture.
- Technologies the subject uses are read deterministically from code where possible, such as its icon library, styling system, UI framework, embedded maps, chat assistant, or on-device model framework.
- A separate model tags each capture from its pixels, its metadata, and an excerpt of the agent session that took it. Deterministic tags and model tags are stored with their source.
- Supplied ontologies, such as Mobbin's or Nicely Done's screen and flow types, can be loaded as taxonomies.
- The long-term goal is automatic collection from every browser, computer, and device an agent uses, with Upshot deciding what to keep and the user able to override each decision in either direction.
- Screenshots taken while testing the user's own apps do not appear in Upshot unless the user includes them.
- Remote sandboxes are the main source of design references. Agents start them on demand, such as cloud agent sandboxes, Amp orbs, NoMac Macs, the rented Mac, and VMPal virtual machines, and they have nothing installed beforehand and are deleted when the work ends. Capture, the live reads, and the context record happen inside the sandbox, and every capture reaches the Upshot library on the user's Mac.

## Initial Version

The initial version collects only what an agent captures on request. When the user asks an agent to capture an app as a design reference, the agent runs its usual capture command through the Upshot CLI. When an agent tests the user's own apps, it uses its capture tool directly, and nothing reaches Upshot.

### Command

The proposed command `upshot capture run [OPTIONS] -- COMMAND [ARGUMENTS...]` runs any capture command and stores what it produced.

- `--subject NAME` names the product shown, such as `Bevel`.
- `--description TEXT` and `--reason TEXT` record what the screen shows and why it is kept.
- `--tag TAG` may repeat.
- `--app-id ID` names a bundle identifier or Android package when the adapter cannot read one.
- `--json` prints the stored captures as JSON on standard error after the command's own output.

The command behaves as follows.

- It runs `COMMAND` unchanged, passes its standard output and standard error through, and exits with its exit status.
- After `COMMAND` exits, while the target still shows the captured screen, the matching adapter reads the live data described in [Adapters](#adapters).
- The adapter finds every file `COMMAND` produced, from the tool's printed output, from the output path in its arguments, or, for an unknown tool, from new image and video files under the paths named in its arguments that were modified after it started.
- Each file is copied into Upshot's `History` folder through `ScreenshotHistoryStore.importScreenshot(from:source:)` or `ScreenshotHistoryStore.importVideo(from:)`, which today are reachable only from the editor's open paths in `UpshotApp.swift` and `AutomationActions.swift`. The original file is never modified.
- A file that is still being written, such as a recording between `record start` and `record stop`, is collected when the command that finishes it runs through `upshot capture run`.
- When `COMMAND` produced no file and the adapter finds no image in its output, the command prints a warning and stores nothing.

The command runs on the machine where the capture tool runs, which is usually a remote sandbox with no Upshot app. It installs there in one step on macOS and Linux and does not use the agent socket in `AutomationCommandLine.swift`, which exists only where the Upshot app runs.

### Adapters

An adapter is a data file that describes one capture tool. Upshot ships adapters for the common tools, and adding a tool needs no code change. Each adapter states:

- the executable names it matches, compared against the basename of `COMMAND`;
- how the tool reports the output path, such as a regular expression over standard output or a JSON field;
- which argument carries the output path;
- how to decode an image the tool returns as base64 in place of a file;
- the live reads to run, each a command or a protocol call with the fields it fills;
- the tool's default output folders, used by the automatic version.

The first adapters cover these classes of capture.

- Web pages through a browser driver. For agent-browser, the path comes from `✓ Screenshot saved to <path>` or `data.path` with `--json`. The live reads use the same `--session` value or `AGENT_BROWSER_SESSION` and call `agent-browser get url`, `agent-browser get title`, and `agent-browser eval`. The `eval` script returns JSON-LD, `og:` meta tags, the rendered font families with their share of visible text, `prefers-color-scheme`, the viewport size and pixel density, and the technology evidence described in [Technology Facts](#technology-facts). Any driver that exposes the Chrome DevTools Protocol gets the same reads through the endpoint that `agent-browser get cdp-url` prints for agent-browser.
- Apple simulators and devices. For `xcrun simctl io` and agent-device, the reads use `xcrun simctl list devices --json` for the device type and runtime, and `xcrun simctl ui <device> appearance`, which prints `light`, `dark`, `unsupported`, or `unknown`. agent-device also reports the foreground app per session through `agent-device appstate`.
- Android devices. For `adb exec-out screencap` and phone-harness, the reads use `adb shell getprop` for the model and Android version. Reading night mode and the foreground package is unverified.
- macOS windows. For `screencapture` and agent-desktop, the reads reuse the source capture Upshot already performs for its own captures, which reads the app name, bundle identifier, window title, browser URL, and the `AXDocument` path with its git repository and branch, as described in [Command-Line Tool](../docs/cli.md).
- Unknown tools. The generic adapter finds files as described in [Command](#command) and reads no live data.

### Session Identity

The command reads the calling agent's session from the environment. In a Claude Code session under T3 Code, `CLAUDE_CODE_SESSION_ID` and `T3CODE_THREAD_ID` are set. Each other harness's variables are added once verified in that harness. Upshot stores the session reference and the working directory, and reads the transcript only when the tagging model runs.

### Agent Skill

A proposed agent skill tells agents to run capture commands through `upshot capture run` when the user asks for a design reference, to supply `--subject`, `--description`, and `--reason`, and to use their capture tools directly when testing the user's own apps. It also covers searching the library and managing the exclusion rules. The existing settings pane `CLI & MCP`, which already installs the CLI, gains a button that installs the skill into a skills folder the user selects.

## Metadata

### Capture Context Record

A stored capture has one context record. Every field in it is optional and records its source.

- The capture group holds the time, the capture tool name and version, the adapter name and version, and the capture mode, such as viewport, full page, window, or device screen.
- The subject group holds the name, the kind (website, web app, iPhone app, iPad app, Android app, Mac app, or Apple Watch app), the URL and canonical URL, the bundle identifier or package name, and the app version.
- The device group holds the model, the operating system and version, the appearance, the viewport size, the pixel density, and the orientation.
- The page group holds the title, the `og:` meta tags, the JSON-LD, and the rendered fonts with their generic class (serif, sans-serif, monospace, or display).
- The agent group holds the subject name, description, reason, and tags written by the agent.
- The session group holds the harness, the session identifier, the thread identifier, and the working directory.

The source of each value is `adapter` for live reads, `environment` for values from the calling process, `file` for values from the media, `agent` for values the agent wrote, `rule` for deterministic derivations, and `model` for model answers. In the source ranking of [Capture Taxonomy](capture_taxonomy.md), `adapter`, `environment`, and `file` rank as `capture_metadata`, and `agent` ranks below `rule` and above `model`, so an agent's description never overrides a measured value.

### Derived after Capture

Upshot's existing `Library Index` already computes colours, appearance from luminance, Vision labels, OCR text, and the Foundation Models platform, interface kind, and visual description for every capture in `History`. Captures from `upshot capture run` receive the same analysis. Technology matching, near-duplicate grouping by Vision feature print, and model tagging also run after capture and rerun when their rules or taxonomy change.

### Technology Facts

Detection covers whole classes of technology through complete rule sets and inventories. A new technology is supported by adding a rule.

- Web pages. The live read stores script URLs, meta tags, JavaScript global names, class names and attributes of elements inside the captured viewport, CSS custom property names, and the path data of inline SVG icons as raw evidence. Matching runs later against the complete fingerprint set of [webappanalyzer](https://github.com/enthec/webappanalyzer), which held 7,728 technologies in 109 categories on 11 December 2026, plus Upshot's own rule file for missing technologies such as StyleX. SVG paths are matched against every icon set in [Iconify icon sets](https://github.com/iconify/icon-sets), which lists 289 sets, so icon libraries without class names, such as Central Icons, are identified.
- Apple app bundles. Upshot records every framework in `Frameworks/` and every library in the Mach-O load commands, which stay readable in FairPlay-encrypted App Store apps installed on a Mac. Across 20 iPhone and iPad apps installed on this Mac, these identified Flutter, React Native, SwiftUI, and MapKit. A linked framework such as `FoundationModels.framework` appears the same way.
- Android packages. Native libraries and manifest components are classified with the complete rule set of [LibChecker](https://github.com/LibChecker/LibChecker).
- Repositories. When a capture's working directory is a git repository, every dependency declared in its manifests and lockfiles is recorded.

Each fact stores its category, value, scope (`declared`, `linked`, `loaded`, or `rendered`), evidence, and rule set version. Only `rendered` evidence settles an answer about the screen itself. The other scopes are search filters and inputs to the tagging model, so a loaded charting library is evidence for a data visualization screen without deciding it. A chat assistant served through the site's own backend leaves no client marker and is left to the tagging model.

### Model Tagging

The tagging model receives the image or sampled video frames, OCR text, the context record, the technology facts, and an excerpt of the originating session limited to the user's request and the agent's messages around the capture. The on-device model's context is 8,192 tokens shared by instructions, schema, image, and response, as measured in [Capture Taxonomy](capture_taxonomy.md), so the excerpt is truncated to fit. Answers follow the answer states and source ranking of that spec.

### Taxonomies

Design attributes, such as visual style, typeface class, imagery, and screen type, are questions in a taxonomy file in the format of [Capture Taxonomy](capture_taxonomy.md). Supplied ontologies load as taxonomy files. Two additions to that format are needed for ontologies like Mobbin's and Nicely Done's: parent and child choices, so filtering on a parent matches its children, and flow records, which label an ordered sequence of screenshots or a time range of a recording.

### Storage

The SQLite index is the source of truth for search. Upshot writes its `upshot:` XMP fields into its own copy of each image and of MP4 and MOV recordings, and writes an `.xmp` sidecar for WebM and MKV, which exiftool 13.65 reads but cannot write.

## Query

`library search`, `library list`, `search_captures`, and `list_captures` gain filters for subject kind and name, device model, operating system, technology and technology category with an optional scope, and taxonomy answers written as `question_id=choice_id`. `library filters` and `list_capture_filter_values` list each with capture counts. A request for a dark, minimalist iPhone screen with a serif typeface becomes `subject_kind=ios_app`, `appearance=dark`, `visual_style=minimalist`, and `typeface_class=serif`, answered from the index. A text-to-image embedding index, which Upshot lacks today, serves requests worded as a need, such as a page for sharing a document, and its results combine with the exact filters.

## Automatic Version

The automatic version collects captures that no agent passed through `upshot capture run`.

### Collection

- A per-user LaunchAgent keeps one Upshot collector process running. The collector watches the default output folders named in the adapters with FSEvents and rescans them at startup. launchd's own `WatchPaths` option is not used, because the `launchd.plist` manual calls it highly discouraged and race-prone.
- The collector reads the session logs of each supported harness for capture commands and their printed output paths. Session logs find captures saved to paths the agent chose and link each capture to its session. Of 12,042 recorded commands mentioning screenshots over 14 days on this Mac, 9,439 wrote to `.local`, scratchpad, `/tmp`, or similar folders outside any tool's default folder.
- Files that are overwritten on every capture, such as phone-harness's `$TMPDIR/phone-harness/background.png`, are copied on each change.
- Images that a tool returns only as base64, such as agent-desktop without a path argument, exist only in the session log and are decoded from it.
- Live data is read when the collector can reach the target while it still shows the captured screen, such as through a browser's DevTools Protocol endpoint. A capture whose target has moved on is stored without the live fields.
- The macOS unified log is not a collection source. `screencapture` entries carry the process and PID but no file path, `tccd` redacts the requesting client as `<private>`, and captures through a browser protocol, `simctl`, or `adb` leave no screen capture entry on the Mac.

### Development Captures

The collector classifies a capture as development work on the user's own product when any of these conditions holds.

- The URL's host is a loopback address, a private network address, or a `.localhost` name.
- The URL's host is a domain the user owns. Upshot settings list these domains, filled from deploy configuration in the user's repositories, such as Cloudflare Wrangler routes and custom domains, `CNAME` files, and Vercel, Netlify, and Fly.io project files, and from deploy commands in session logs that print the deployed URL.
- The bundle identifier or Android package matches one built from the user's repositories, such as an Xcode `PRODUCT_BUNDLE_IDENTIFIER` or a Gradle `applicationId`.
- The capture was taken inside a session whose working directory is one of the user's repositories and whose target matches that repository's product.

When none of these conditions can be decided, the tagging model reads the session excerpt and answers whether the capture shows the user's own product, and the answer is stored with source `model`.

### Exclusion Settings

Rules in Upshot settings exclude or include captures by URL pattern, all URLs, application, or development classification. The default rule set excludes development captures, so a development capture is stored only when an include rule matches it. Agents read and change the same rules with the proposed CLI commands `upshot capture rules list`, `upshot capture rules add`, and `upshot capture rules remove`, and the matching MCP tools. A rule naming a specific URL or application overrides a broader rule, so the user can include one development site or exclude one external site. An excluded capture is not copied into the library, and its exclusion is logged with the rule that matched. Exclusion rules also apply to `upshot capture run`, except the development classification, because a capture made through that command was requested.

## Logging

For every capture handled by `upshot capture run` or the collector, Upshot emits one wide event, `agent_capture_handled`, with the adapter, capture tool and version, file kind, byte and pixel size, duration, session reference, populated field names, live read results with elapsed time per read, the classification and its evidence, the matched rule, the outcome (stored, excluded, duplicate, or failed), and total elapsed time.

## Verification

Every item below is shown by running the installed Upshot build on real targets and inspecting `library search`, `library metadata`, and the `agent_capture_handled` log events.

- `upshot capture run -- agent-browser screenshot` on an external site stores one capture with the URL, title, JSON-LD, fonts, appearance, and technology evidence, and the same capture through Playwright's DevTools endpoint produces the same context record apart from the tool.
- A capture through agent-device on a dark-mode simulator is found with `appearance=dark` and `subject_kind=ios_app`.
- A capture through `adb exec-out screencap` stores the device model and Android version.
- A capture through a tool with no adapter stores the file and no live data.
- A capture command run without `upshot capture run` adds nothing to the library in the initial version.
- In the automatic version, captures of a `.localhost` site, of a deployed domain from the user's repositories, and of a locally built simulator app are classified as development captures and excluded with no rules added, and an include rule for one of them stores it.
- A technology rule added to Upshot's rule file, with no code change, matches existing captures on the next analysis.

## Phases

- Phase one builds six pieces in parallel. They are the `upshot capture run` command with the adapter format and generic adapter, the web adapter, the Apple simulator and device adapter, the Android adapter, the macOS window adapter, and the context record storage with XMP, sidecars, and session identity. `phoenix` reviews each piece.
- Phase two starts after phase one and builds four pieces in parallel. They are the agent skill and its settings installer, the query filters, the technology detectors for web pages, app bundles, Android packages, and repositories, and model tagging with the session excerpt. `phoenix` reviews each piece.
- Phase three starts after phase two and builds three pieces in parallel. They are the LaunchAgent collector with folder watching and session-log reading, development classification, and the exclusion settings with their CLI commands and MCP tools. `oracle` reviews the classification design, and `phoenix` reviews the rest.
- Phase four starts after phase two and builds the taxonomy format additions, the design reference taxonomy, the ontology import, and the text-to-image embedding index, each measured with the evaluation protocol in [Capture Taxonomy](capture_taxonomy.md) before it ships.
