---
review_status: unreviewed
approval_status: rejected
implementation_status: not_implemented
related_specs: specs/capture_taxonomy.md
related_research: research/deterministic_metadata_vs_llm_tags/findings.md, research/screen_interface_taxonomy_design/findings.md, research/agent_design_reference_and_curated_context_search/findings.md
---

# Agent Capture Import and Context

## Purpose

Coding agents take most screenshots and screen recordings on this Mac, with whichever automation tool they use that month: agent-browser, agent-desktop, agent-device, phone-harness, Playwright, `screencapture`, `xcrun simctl`, or `adb`. Upshot becomes the library for the captures an agent decides to keep, with the same enrichment, filters, and agent search that Upshot applies to its own captures.

The design consists of these parts.

- one import operation that accepts a finished screenshot or recording and an optional context record
- collectors that take a capture from a live web page, simulator, device, or window and fill the context record from that target through the platform's own protocol
- subject facts read deterministically from a site's rendered code, an app bundle, or a repository
- a design reference taxonomy and query filters built on [Capture Taxonomy](capture_taxonomy.md)

The only contract between a capture tool and Upshot is a media file plus an optional JSON context record. Replacing a capture tool changes nothing in Upshot.

## Design Constraints

- Capture tools are replaceable. Upshot contains no code that recognizes a capture tool's command syntax. Tool knowledge lives only in optional collectors that speak a platform protocol, such as the Chrome DevTools Protocol, which any Chromium driver exposes.
- Saving is an explicit act by the agent. Recorded agent tool calls on this Mac from 27 November to 11 December 2026 contain 12,042 commands that mention `screenshot` or `screencapture`, and 9,439 of them also name a `.local`, scratchpad, `/tmp`, `TMPDIR`, or `qa-screenshots` location. Most captures are verification evidence. A library that ingests every capture would be dominated by them.
- Context is collected per capture, while the target is visible. One agent command or script can take several captures of different screens. Context reconstructed after the command ends describes the last screen at best.
- Session identity comes from the environment. In a Claude Code session under T3 Code, the shell environment defines `CLAUDE_CODE_SESSION_ID` and `T3CODE_THREAD_ID`. The variables of other harnesses are not established.

## Rejected Approach

An agent hook on `PostToolUse` that recognizes capture commands and forwards their output to Upshot was considered and rejected:

- The hook receives a command string after the command ends. URL, title, fonts, device, and appearance exist only in the live target, which may already show another screen.
- Finding the output file requires parsing each tool's syntax. Of the 1,502 agent-browser screenshot commands in the period above, 735 pass the output path through a shell variable. agent-browser without a path writes a generated temporary file name, and agent-desktop without a path returns base64 and writes no file.
- Captures made inside scripts, MCP tools, virtual machines, and SSH sessions are invisible to the hook or leave the file on another machine.
- The hook cannot tell a design reference from a verification capture.

Installing such a hook automatically with Upshot leaves every defect in place, because each comes from the hook's position in the harness.

## Import Operation

### Interfaces

- The proposed CLI command `upshot library import FILE [--context FILE|-] [--json]` reads the context record from a file or standard input.
- The proposed MCP tool `import_capture` takes `path` and an optional `context` object with the same schema.
- Both return the capture id, the path in the `History` folder, and any context validation warnings, in the result shape of `get_capture`.

`ScreenshotHistoryStore.importScreenshot(from:source:)` and `ScreenshotHistoryStore.importVideo(from:)` exist today. They are reached only from the screenshot editor's open paths in `UpshotApp.swift` and `AutomationActions.swift`, and no CLI command or MCP tool exposes them. The import operation calls them, stores the context record, writes the `upshot:` XMP fields described in [Command-Line Tool](../docs/cli.md), and queues analysis by the `Library Index`.

### Behavior

- Accepted media are PNG, JPEG, HEIC, and GIF images, and finished MP4 and MOV recordings. A file still being written is rejected with an error that says to import after the recording stops.
- Upshot computes the SHA-256 of the file bytes. An import with the same bytes and an identical context record returns the existing capture. The same bytes with a different context record create a new capture that shares the stored file, because two deliberate captures of one screen can carry different reasons.
- An invalid context record field is dropped with a warning naming the field and the accepted values. The media is still imported.
- Each import is logged as one `capture_imported` event with the capture id, media kind, byte size, pixel size, duration, context schema version, the populated context field names, the collector name, the duplicate outcome, and elapsed time.

## Context Record

The context record is a JSON object with `schema: "upshot.capture_context"` and `version: 1`. Every field is optional. Each group below states who supplies it.

### Capture Group

Supplied by the collector or the capturing agent:

- `captured_at`
- `capture_tool` with `name` and `version`
- `capture_mode`, one of `viewport`, `full_page`, `window`, `device_screen`, and `area`

### Subject Group

The subject is the product the capture depicts, which differs from the container app when a browser, a simulator, or iPhone Mirroring shows it:

- `subject_name`, such as `Bevel`
- `subject_kind`, one of `website`, `web_app`, `ios_app`, `ipados_app`, `android_app`, `macos_app`, and `watchos_app`
- `url` and `canonical_url`
- `bundle_identifier` or `package_name`, and `app_version`

### Device Group

- `device_model`, `os_name`, and `os_version`
- `appearance_requested`, either `light` or `dark`, present only when the collector or tool set the appearance before capture
- `viewport_width`, `viewport_height`, `pixel_density`, and `orientation`

### Page Group

Read from a live web page:

- `title`, `open_graph`, and `json_ld`
- `fonts`, listing each rendered family with its role (`heading`, `body`, or `monospace`), its area share of visible text, and its generic class (`serif`, `sans_serif`, `monospace`, or `display`)

### Agent Group

Written by the capturing agent:

- `title`, `description`, and `reason`, the last stating why the screen is worth keeping
- `collection`, such as `design_reference` or `working`
- `tags`

### Session Group

- `harness`, `session_id`, and `thread_id`
- `working_directory`

When the CLI is called without session fields, it fills `session_id` from `CLAUDE_CODE_SESSION_ID` and `thread_id` from `T3CODE_THREAD_ID` when they are set, with `harness` set accordingly. Upshot stores the session reference and never copies transcript text automatically. The agent puts the relevant request in `reason`.

### Provenance

Every stored value records its source: `collector` for values read from the live target by code, `environment` for values read from the calling process, `file` for values read from the media, and `agent` for values the agent wrote. In the source ranking of [Capture Taxonomy](capture_taxonomy.md), `collector`, `environment`, and `file` values rank as `capture_metadata`, and `agent` ranks below `rule` and above `model`. An agent's description is a claim by a language model and never overrides a measured fact.

## Collectors

A collector is an Upshot command that takes the capture itself and fills the context record from the live target. Collectors are optional. A file from any tool, a virtual machine, or a remote Mac imports with a context record the agent writes.

- The proposed web collector `upshot capture web --cdp URL [--full-page]` attaches to any Chrome DevTools Protocol endpoint, captures through the protocol, and reads the page group, viewport, pixel density, `prefers-color-scheme`, and the web subject facts below in the same attachment. agent-browser prints its endpoint with `agent-browser get cdp-url`. Playwright and Chrome expose the same protocol, so the collector survives a change of browser driver.
- The proposed simulator collector `upshot capture simulator [--udid UDID]` targets every simulator runtime that `xcrun simctl` manages. It captures with `xcrun simctl io` and reads the appearance with `xcrun simctl ui <device> appearance`, which reports `light` or `dark`, and the device type and runtime from `xcrun simctl list --json`.
- The existing command `upshot capture window` covers any macOS window. For the iPhone Mirroring window, bundle identifier `com.apple.ScreenContinuity`, the rule `iphone_mirroring_window` in [Capture Taxonomy](capture_taxonomy.md) settles the platform. Capture of that window by Upshot is untested.
- The proposed Android collector `upshot capture android [--serial SERIAL]` captures with `adb exec-out screencap -p`, which phone-harness also uses, and reads the model and OS version with `adb shell getprop`. Reading the night mode setting and the foreground package is unverified.

Simulator capture of watchOS, tvOS, and visionOS runtimes is unverified. No collector reaches a physical Apple Watch, so its screens enter the library only as imported files.

## Subject Facts from Code

### Coverage

Detection covers whole classes of technology through rule sets and complete inventories, and never through a hand-picked list of libraries. Upshot records every match a rule set produces and every raw name a source exposes, such as every declared dependency, every embedded or linked framework, every rendered font family, and every matched icon set. A new technology is supported by adding a rule in the rule set's format, without a code change. The libraries named in this section are verification cases that show a mechanism works.

### Scope and Storage

A subject fact describes a site, an app version, or a repository commit, so Upshot detects it once per subject and joins it to every capture of that subject. Each stored fact has these fields.

- `category`, taken from the rule set's category list, such as UI frameworks, JavaScript graphics, maps, live chat, or mobile frameworks
- `value`, the technology name from the rule set, or the raw package, framework, or library name when no rule matches
- `scope`, which is `declared` when a manifest lists the technology, `linked` when an app binary loads it, `loaded` when a page loaded it, and `rendered` when its marker intersects the captured viewport
- `evidence`, naming the marker, file, or load command that matched
- `detector`, naming the rule set and its version, so a changed rule set reruns on existing captures

A raw name that matches no rule is stored with an empty `category`, so a rule added later classifies it without a new capture.

A technology fact is never a fact about the screen. A library in the JavaScript graphics category loaded on a page is evidence for a screen purpose such as `diagramming` or `monitoring`, passed to the model as an input. A rule settles that answer only when the library's `rendered` element fills most of the captured viewport.

### Web Pages

Detection runs inside the web collector against the rendered DOM, loaded scripts, computed styles, JavaScript globals, headers, cookies, and meta tags. The rule set is the complete fingerprint set of [webappanalyzer](https://github.com/enthec/webappanalyzer), which on 11 December 2026 held 7,728 technologies in 109 categories. [wappalyzergo](https://github.com/projectdiscovery/wappalyzergo) consumes the same set and documents detection over JavaScript properties and the rendered DOM. A technology absent from that set, such as StyleX, gets a rule in the same format in Upshot's own rule file.

These detectors apply to whole classes.

- Every technology whose rule includes a DOM selector is tested against the captured viewport, which gives the `rendered` scope.
- Every inline SVG icon on the page is matched by normalized path data against every icon set in the [Iconify icon sets](https://github.com/iconify/icon-sets) collection, which lists 289 sets. Icon sets missing from Iconify are added from their published packages. Path matching works whether or not the library adds class names.
- Every rendered font family is recorded with its generic class in the page group.

Verification cases with markers confirmed in source:

- Lucide icons carry the class `lucide-<icon name>`, built in `packages/shared/src/build/buildLucideIconNode.ts` of [lucide](https://github.com/lucide-icons/lucide).
- React Flow renders its container with the class `react-flow`, in `packages/react/src/container/ReactFlow/index.tsx` of [xyflow](https://github.com/xyflow/xyflow).
- Tailwind CSS is matched by `--tw-` custom properties and the other patterns in webappanalyzer's `Tailwind CSS` entry.
- D3 stores bound data in the `__data__` property of DOM nodes, in `src/selection/datum.js` of d3-selection.
- Central Icons components in `@central-icons-react/round-outlined-radius-2-stroke-1.5` version 1.2.94 emit no identifying class or data attribute, so only path matching identifies them.

A chat assistant whose requests go through the site's own server leaves no client marker, and the taxonomy handles it.

### App Bundles

- Upshot records every embedded framework in an iPhone, iPad, or Mac app bundle's `Frameworks/` folder and every library in the Mach-O load commands of its executables. Both stay readable in FairPlay-encrypted App Store binaries. An App Store iPhone app installed on this Mac reported `cryptid 1`, and `otool -L` still listed `Flutter.framework`, Firebase, and Sentry.
- Upshot's rule file maps framework and library names to categories in the same format as the web rule set. In a survey of the 20 iPhone and iPad apps installed on this Mac under `/Applications/*.app/Wrapper`, framework names and load commands identified Flutter, React Native, SwiftUI, and MapKit. A linked system framework such as `FoundationModels.framework` appears the same way, although none of the 20 apps links it.
- Android APKs are pulled with `adb shell pm path` and `adb pull`. Upshot records every native library and manifest component and classifies them with the complete rule set of [LibChecker](https://github.com/LibChecker/LibChecker), whose rules version 51 holds 1,585 native library rules and rules for 583 activities, 301 services, 146 receivers, and 171 providers.
- Bundles are available for iPhone and iPad apps installed on a Mac, simulator builds, Android devices reachable over `adb`, and builds of the agent's own projects. Reading an App Store app that exists only on a physical iPhone is not established.

### Repositories

For the agent's own projects, the context record may name `repository_root` and `commit`. Upshot records every dependency declared in every manifest and lockfile at that commit, for each package ecosystem whose format it parses, with scope `declared`. Package names map to categories through the rule file, and unmatched names stay raw.

## Design Reference Taxonomy

A second taxonomy file in the format of [Capture Taxonomy](capture_taxonomy.md), with id `design_reference`, applies to captures whose `collection` is `design_reference`. Each question covers one class of design attribute, and its choice list comes from a published vocabulary for that class and from the evaluation. The values below are examples of each class.

- `visual_style`, multiple choice, with choices such as `minimalist`, `dense`, `editorial`, or `playful`
- `typeface_class`, single choice, with a top level such as `serif`, `sans_serif`, `monospace`, or `display` and finer classes from an established typeface classification such as Vox-ATypI, settled by a rule from the page group's `fonts` for web captures and answered by the model otherwise
- `imagery`, single choice, with choices such as `photography_heavy`, `illustration`, or `text_only`
- `ui_pattern`, single choice drawn from published screen pattern vocabularies, such as Mobbin's screen types, Nicely Done's page types, and the Enrico screen topics, after each is examined for definitions that match the annotation target

Every choice list is measured with the evaluation protocol in [Capture Taxonomy](capture_taxonomy.md) before it ships.

## Query Interface

`library search`, `library list`, `search_captures`, and `list_captures` gain these filters, and `library filters` and `list_capture_filter_values` list each with capture counts:

- `collection`, `subject_kind`, and `subject_name`
- `device_model` and `os_name`
- `tech` and `tech_category`, which match any subject fact by technology name or rule set category, such as `tech=Lucide` or `tech_category=Maps`, with an optional `scope`
- taxonomy answers, written `question_id=choice_id`, such as `typeface_class=serif`

Each result reports, for every matched filter, the stored value's source and, for subject facts, the detector and evidence. A request for a dark, minimalist iPhone screen with a serif typeface becomes `collection=design_reference`, `subject_kind=ios_app`, `appearance=dark`, `visual_style=minimalist`, and `typeface_class=serif`, answered from the SQLite index.

## Distribution

Upshot ships the CLI and the MCP server today. A proposed skill teaches agents when to save a capture as a design reference, how to run a collector or write a context record, and how to query the library. Registering the skill needs the human user's approval. On this Mac, any agent hook is a Hammurabi definition that needs the human user's approval of the exact definition. The import operation works with every hook disabled.

## Non-Goals

- Capturing pages behind a login is the browser driver's responsibility. The web collector attaches to whatever session that driver holds.
- Upshot drives no apps and replaces no automation tool.

## Verification

Each item is shown by running the installed Upshot build, followed by `library search` and `library metadata` output:

- A web capture through the CDP collector attached to agent-browser returns the URL, title, fonts, appearance, and Tailwind and Lucide facts, and the same page captured through Playwright's endpoint returns an identical context record apart from `capture_tool`.
- A simulator capture after `xcrun simctl ui <device> appearance dark` is found with `appearance=dark` and `subject_kind=ios_app`.
- An iPhone Mirroring window capture is found with `depicted_platform=ios`.
- Bundle facts for the 20 installed iPhone and iPad apps match a hand inspection of each `Frameworks/` folder and `otool -L` listing.
- A file imported twice with the same context returns one capture, and with a different `reason` returns two.
- A sample of sites stratified by webappanalyzer category returns a technology in each category that the pages load, matching a hand inspection of each page.
- A technology added as one rule in Upshot's rule file, with no code change, is detected on the next analysis of existing captures.
- Captures an agent never imports are absent from the library.

## Phases

- Phase one builds, in parallel, the import CLI command and MCP tool, the context record storage with its XMP fields and provenance, and the session environment read.
- Phase two starts after phase one and builds, in parallel, the web collector with its web detectors, the simulator collector, the Android collector, the app bundle detector, and the repository detector.
- Phase three starts after phase two and covers the `design_reference` taxonomy evaluation, the query filters, and the skill.
- A `phoenix` review follows each phase.
