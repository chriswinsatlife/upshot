---
review_status: unreviewed
approval_status: not_approved
---

# Command-Line Tool

The app executable provides `--cli`. A symlink named `upshot` selects CLI mode automatically. CLI mode exits before SwiftUI starts and launches Upshot silently in the background when needed (pass `--no-launch` to opt out). Enable **Allow CLI & AI agents** in **Settings → CLI & MCP**.

## Installation

Install the symlink directly from **Settings → CLI & MCP → Install CLI**, or run:

```sh
/Applications/Upshot.app/Contents/MacOS/Upshot --cli install-cli
```

This links `/Applications/Upshot.app/Contents/MacOS/Upshot` to `~/.local/bin/upshot` (pass `--path FILE` to choose another destination, or `uninstall-cli` to remove it). Ensure `~/.local/bin` is on `PATH`. The symlink follows app updates at the same installation path.

Without a symlink, invoke the app executable with `--cli` followed by the same arguments. For a development build, use the executable inside the Upshot Dev app and pass `--cli --dev`.

## Commands

```sh
upshot --help
upshot --version
upshot status [--json]
upshot actions [--json]
upshot library search [QUERY] [--platform ios,ipados] [--interface-kind dialog] [--appearance dark] [--color blue --min-color-share 0.3] [--app ...] [--since 2026-12-01] [--until 7d] [--sort relevance|newest|oldest] [--offset N] [--limit N] [--json]
upshot library list [--kind all|screenshots|recordings] [--query TEXT] [same filters, sort, and paging as search] [--json]
upshot library latest [--kind all|screenshot|recording] [same filters as search] [--json]
upshot library filters [--json]
upshot library similar [CAPTURE] [--kind all|screenshots|recordings] [--limit N] [--json]
upshot library metadata [FILE|CAPTURE] [--json]
upshot library sync-markdown [--output DIR] [--json]
upshot completions zsh   # also supports bash and fish
upshot capture fullscreen [--display 1|main] [--output "$HOME/Desktop/capture.png"] [-f]
upshot capture window [--app Safari] [--window Title] [--output "$HOME/Desktop/window.png"]
upshot capture area [--rect 100,100,800,600] [--output "$HOME/Desktop/area.png"]
upshot capture fullscreen --output - > "$HOME/Desktop/capture.png"
upshot capture text [--app Safari] [--output "$HOME/Desktop/captured-text.txt"]
upshot capture area-copy
upshot capture area-save
upshot capture area-upload --json
upshot capture self-timer --delay 5
upshot recording start [--display 1|main] [--app Safari] [--rect 100,100,800,600] [--countdown 0]
upshot recording pause
upshot recording resume
upshot recording stop [--wait] [--json]
upshot editor open --path "$HOME/Desktop/capture.png"
upshot library open
upshot settings screenshots
```

The action commands correspond directly to the routes in [URL Scheme](url-scheme.md). The command is the first route component; the action is the second component. `upshot actions` reads the running app's registry, so newly integrated cases appear automatically.

## Options

- `--output FILE|-`: write the completed capture to a file (`.png` for screenshots, UTF-8 for text), or pass `-` to write raw PNG/text bytes to stdout. Relative paths resolve against the CLI's current directory. The parent directory must exist. Existing files are preserved unless `-f` / `--overwrite` is passed.
- `-f`, `--overwrite`: replace an existing file at `--output`.
- `--clipboard`: also copy the captured screenshot or recognized text to the clipboard.
- `--display TARGET`: target display for headless capture or recording (`1`-based index, `main`, or display ID).
- `--window TARGET`: target window title substring or numeric window ID for headless capture or recording.
- `--app TARGET`: target application name or bundle ID substring for headless capture or recording.
- `--rect X,Y,W,H`: target rectangle in top-left screen points (relative to `--display` if set) for headless capture or recording.
- `--delay SECONDS`: countdown delay for captures (0–3600 seconds; self-timer defaults to 5).
- `--countdown SECONDS`: countdown delay for `recording start` (0–3600 seconds).
- `--wait`: wait for `recording stop` to finish finalizing and return the finished recording ID and package path.
- `--path FILE`: choose an image, video, recording project, image to combine, or watermark image for the corresponding command (or destination for `install-cli` / `uninstall-cli`).
- `--value VALUE`: supply an editor style, numeric value, Boolean, or JSON settings object. Shell-quote JSON objects to preserve their punctuation.
- `--kind KIND`: filter library results by `all`, `screenshots`, or `recordings`.
- `--query TEXT`: full-text BM25 query across OCR text, AI titles, keywords, visual descriptions, color names, appearance, platforms, interface kinds, image labels, URLs, domains, git repos, apps, and transcripts. Captures that match every word come first, followed by captures that match any word. Each result's `queryMatch` field is `all_words` or `any_word`.
- `--platform LIST`: filter library results by platform (`macos`, `ios`, `ipados`, `android`, `web`, `terminal`, `none`). `mac`, `iphone`, and `ipad` are accepted for `macos`, `ios`, and `ipados`.
- `--interface-kind LIST`: filter library results by interface kind (`full_screen`, `window`, `panel`, `dialog`, `menu`, `notification`, `device_screen`, `not_interface`). Hyphens and spaces are read as underscores.
- `--appearance LIST`: filter library results by appearance (`dark`, `light`, `mixed`).
- `--color LIST`: filter library results by dominant color name (`black`, `white`, `gray`, `brown`, `red`, `orange`, `yellow`, `green`, `teal`, `blue`, `purple`, `pink`). `grey` is accepted for `gray`.
- `--min-color-share N`: with `--color`, require the named colors together to cover at least this share of the image, from above 0 to 1. Without it, any amount of a named color matches.
- A LIST is one value or several values separated by commas, and a capture matches when it has any of them. Different filters combine, so a capture must match every filter given. An unknown value stops the command with an error that lists the accepted values.
- `--app TEXT`: filter library results by application name or bundle ID substring.
- `--domain TEXT`: filter library results by captured website domain or URL substring.
- `--repo TEXT`: filter library results by git repository name or path substring.
- `--branch TEXT`: filter library results by git branch substring.
- `--category CAT`: filter library results by category (`code`, `design`, `website`, `document`, `chat`, `email`, `data`, `error`, `receipt`, `social`, `media`, `settings`, `other`).
- `--since DATE` / `--until DATE`: filter library results by date, ISO-8601 time, or duration before now (`30m`, `24h`, `7d`, `2w`). A date without a time is local time: `--since 2026-12-10` starts at the beginning of that day and `--until 2026-12-10` ends at the end of it. A value that is neither stops the command with an error.
- `--has-url`: only include captures with a captured browser URL.
- `--sort ORDER`: `relevance` (the default) ranks by BM25 with a query and falls back to `newest` without one. `newest` and `oldest` order by capture time. With a query, captures that match every word still come before captures that match any word, and each group is ordered by time.
- `--offset N`: skip the first N results. Pass the next offset that the previous page printed.
- `--limit N`: maximum entries per page (default 20, at most 200).
- `--dev`: use the existing `agent-dev.sock` socket.
- `--socket FILE`: use a specified Unix socket. This overrides earlier socket options.
- `--no-launch`: do not auto-launch Upshot when the socket is unavailable.
- `--timeout SECONDS`: wait for a response for this duration. The default is 300 seconds. A timed-out request may still finish in the app. Check the app before repeating a capture or recording command.
- `--json`: print the structured result instead of its primary value.
- `-v`, `--version`: print the Upshot version.

## Results

Successful screenshot commands print a file path. Capture Text prints recognized text unless `--output` supplies a destination, in which case the command prints the destination path. Capture Area and Save prints the saved export path. Capture Area and Upload returns a history path and an upload URL in JSON. Other actions print `accepted` once the app accepts the operation.

Fullscreen, window, and area captures use the existing capture coordinator and preserve configured after-capture actions. The named copy, save, and upload commands run only the named output action and preserve the capture in history.

Recording start, stop, restart, and discard acknowledge acceptance. Recording preparation and finalization continue in the app. Stop does not return an exported movie path. Recording export remains available through the existing MCP tools.

A successful command exits with status 0. Invalid arguments, app errors, cancellation, unavailable sockets, and disconnected sockets exit with status 1 and print the error to standard error. CLI commands never retry a request automatically.

Capture Previous Area uses the coordinator's saved screenshot rectangle and normal output processing. Capture All-In-One opens the shared selector; its Recording and Scrolling modes return acceptance without a screenshot. An output destination requires a screenshot.

## Capture Metadata

When Upshot imports a screenshot into History, it records the app name, bundle ID, and window title of the captured window. A window capture uses the selected window, an area capture uses the window under the selection, and a fullscreen capture uses the frontmost app's window on that display. It reads the browser URL and domain from the window when the app exposes them. It also reads the document path from the window's Accessibility `AXDocument` attribute. When that document is inside a git repository, Upshot records the repository name, repository root, and current branch. `library metadata` and the MCP tool `get_capture` with `include_metadata` read these values back from the file.

Upshot writes the values into image formats that support lossless ImageIO XMP modification:

- `xmp:CreatorTool`: `Upshot`.
- `dc:title`: the Library Index AI title, or the window title when no AI title exists.
- `dc:description`: the start of the recognized text.
- `dc:subject`: the category, app name, domain, repository name, and Library Index keywords.
- `upshot:` fields in the namespace `https://upshot.chrisyork.co/ns/1.0/`: `captureId`, `appName`, `bundleIdentifier`, `windowTitle`, `url`, `domain`, `documentPath`, `repoName`, `repoRoot`, `gitBranch`, and `category`.

Upshot also sets the Spotlight extended attributes `kMDItemWhereFroms` (URL and app name) and `kMDItemKeywords` (the `dc:subject` values). Single-frame PNG files are re-encoded losslessly to add the XMP, so pixels, color profile, and resolution stay unchanged. Successful XMP writes are logged as `screenshot_file_metadata_written` with the method used and whether the capture ID read back correctly.

Formats without lossless ImageIO XMP support, including GIF and animated PNG, retain their image contents and animation frames. Upshot skips XMP embedding, writes the Spotlight extended attributes, and logs `screenshot_xmp_write_skipped` with the image type, reason, capture ID, and whether any Spotlight attribute was written. `library metadata` returns those attributes under `spotlight`; no Upshot XMP fields are added. Genuine image write failures remain logged as `screenshot_xmp_write_failed`.

The History file, the `--output` copy, the MCP `capture_screen` `output_path` copy, and saved exports all carry the same metadata. The Library Index rewrites it after analysis adds the AI title and keywords.

Before a Cloud upload, Upshot makes a copy with the XMP and Spotlight attributes removed, confirms that the copy contains no `upshot:` namespace and none of the private fields, and uploads that copy. The removal is logged as `screenshot_upload_metadata_stripped`. If the copy still contains metadata, the upload stops with the error "Upshot could not remove the capture's app, website, and repository metadata, so the image was not uploaded." Recordings are uploaded without this step.

## Search Index

`library search` and `library list` print one capture per line on standard output and a page line on standard error, such as `Captures 21–40 of 306, sorted by relevance. Next page: --offset 40`. With `--json`, the result holds `captures`, `count` (captures on this page), `total` (every matching capture), `offset`, `nextOffset` (null on the last page), and `sort`. The MCP tools `search_captures` and `list_captures` take the same filters as arguments, named `platform`, `interface_kind`, `appearance`, `color`, `min_color_share`, `sort`, and `offset`, and return the same fields. A LIST argument can also be a JSON array of strings.

`library filters` and the MCP tool `list_capture_filter_values` list the values each filter accepts with the number of captures that have each value. Kind, platform, interface kind, appearance, color, and category list every accepted value, including values no capture has. App, domain, repository, and branch list the 100 most common values. Each filter also reports `capturesWithoutValue`, which counts captures with no value for that field, such as captures the Library Index has not analyzed yet. The result also gives the oldest and newest capture dates.

`library search`, `library list`, and the MCP tools `list_captures` and `search_captures` query the SQLite FTS5 database `Application Support/Upshot/Library Index/search.sqlite`. It covers every History capture and recording session. The database is rebuilt from History and the Library Index before each search. `library sync-markdown` and the MCP tool `sync_markdown_index` write one Markdown file per capture, with YAML frontmatter, recognized text, and transcript, to `Application Support/Upshot/Markdown Index` unless `--output` names another directory.

The Library Index also stores visual fields for each screenshot and recording, and the search database indexes them. Core Image k-means clustering on a 256-pixel copy of the image gives up to eight sRGB colors, each with a hex value, a color name, and its share of the image; colors under 2% of the image are dropped. The appearance is `dark` when at least 60% of the image has luminance under 0.3, `light` when at least 60% has luminance over 0.7, and `mixed` otherwise. Vision image classification adds up to five labels that pass a precision of 0.9 at a recall of 0.1. On macOS 27 and later, when the on-device Foundation Models model offers the vision capability, the model receives the image with its recognized text and returns the platform (`macos`, `ios`, `ipados`, `android`, `web`, or `none`), the interface kind (`full_screen`, `window`, `panel`, `dialog`, `menu`, `notification`, `device_screen`, or `not_interface`), and a one-sentence visual description. The platform is `terminal` when the source app's bundle identifier belongs to a known terminal emulator and the model did not return `none`. Analysis version 3 introduced these fields, so the app reads every earlier capture again in the background after an upgrade.

## Socket Protocol

The CLI connects to the existing agent socket and sends one newline-delimited JSON-RPC request. The app retains its existing same-user socket check and agent-server preference.

```json
{"jsonrpc":"2.0","id":1,"method":"upshot/perform","params":{"route":"capture/area","parameters":{"output":"/tmp/capture.png"}}}
```

`upshot/actions` returns the route and title of every action. `upshot/perform` returns an action result or JSON-RPC error code `-32001`. The existing MCP methods retain their behavior.

The release socket is in `~/Library/Application Support/Upshot/agent.sock`. The Dev socket is in the same directory with the name `agent-dev.sock`.

## Verification

Run `upshot --help` without the app to verify CLI dispatch. With the app running, run `upshot actions --json` and compare routes against the shortcut catalog. Capture an area to a new PNG destination and inspect the file, dimensions, and contents. Repeat with the same destination and confirm the existing file remains unchanged. Cancel an area selection and confirm a nonzero exit status. Record briefly, pause, resume, and stop; verify the resulting recording project in the Library.

Successful captures log `Automation capture completed action=<route> path=<path>`. Every successful action logs `Automation action completed action=<route>`. Failed app actions log `Automation action failed action=<route> error=<reason>`.

Library selection commands include `library preview`, `library edit`, `library rename`, `library copy`, `library export`, `library reveal`, `library trash`, and `library refresh`. The current Library selection supplies the captures. Dialog-based commands open the existing dialog and retain its confirmation behavior.

Recording editor commands include `editor recording-save`, `editor recording-undo`, `editor recording-redo`, `editor recording-play`, `editor recording-pause`, `editor recording-export`, `editor recording-export-audio`, and `editor recording-cancel-export`. An optional `--path` chooses an already-open recording. Movie and audio exports continue asynchronously in the editor.

Screenshot editor commands `editor save`, `editor save-copy`, `editor done`, `editor share`, `editor undo`, and `editor redo` use the registered callbacks of the frontmost visible screenshot editor. The editor must be idle and outside cropping mode.

## Integrated Commands

Every command below also appears in `upshot actions` and the searchable shortcut catalog. Parameter semantics and all accepted values are in [URL Scheme](url-scheme.md).

```sh
upshot capture previous-area
upshot capture all-in-one
upshot capture smart-element
upshot selection toggle-crosshair
upshot selection toggle-magnifier
upshot desktop toggle-icons
upshot library history
upshot library restore-last
upshot library copy-text
upshot library detect-codes
upshot recording toggle-pen
upshot recording clear-pen
upshot editor recording-export-gif
upshot editor highlighter
upshot editor measure
upshot editor text-plain
upshot editor text-label
upshot editor text-callout
upshot editor redaction-style --value hexagonal
upshot editor rotate-clockwise
upshot editor rotate-counterclockwise
upshot editor flip-horizontal
upshot editor flip-vertical
upshot editor combine-side-by-side --path "$HOME/Pictures/second.png"
upshot editor combine-stacked --path "$HOME/Pictures/second.png"
upshot editor drawing-smoothing --value 0.62
upshot editor object-shadows --value true
upshot editor expand-canvas --value true
upshot editor always-on-top --value true
upshot editor color-adjustments --value '{"exposure":0,"contrast":1,"saturation":0.5,"temperature":0}'
upshot editor watermark --value '{"text":"Upshot","position":"bottomRight","opacity":0.5,"rotationDegrees":0}'
upshot editor watermark --path "$HOME/Pictures/watermark.png"
```

Live pen commands require an active, unpaused recording. GIF export requires an open recording editor. Library recognition commands require one selected screenshot. Annotation actions require an idle screenshot editor. Combining without `--path` opens the image chooser. Watermark, smoothing, shadows, canvas expansion, and always-on-top actions support parameterless toggling as documented in URL Scheme.

All screenshot-producing commands apply screenshot output preferences before history import. Capture Text bypasses screenshot output processing. Failed processing retains the raw capture and reports Capture failed.
