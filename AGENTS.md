# AGENTS.md

- Read `docs/development.md` before changing code and `docs/release.md` before publishing a release.
- The human user runs only the regular `Upshot` app (`co.chrisyork.upshot`). Never ask the human user to use the `Upshot Dev` build.
- Agents may open `Upshot Dev` (`co.chrisyork.upshot.dev`) to test their own changes, and quit it when the test ends.
- Never use OpenAI models for design work of any kind, native or web: layout, visual design, component styling, or design review.

## Linux checks before a Mac

Run `scripts/linux-check.sh` on the Linux orb before starting a Mac. `.agents/setup` installs Swift 6.4.3 with swiftly and the apt packages it needs. The checks need about 650 MiB of memory. The script runs four checks from the repository root:

- A syntax parse of every app, package, and tool file. The `research/` and `scripts/` files do not parse as one module and are excluded.
- `scripts/check-screenshot-save.swift`, compiled with `Upshot/ScreenshotEditFileTransaction.swift`.
- `scripts/check-editor-viewport.swift`, compiled with `Upshot/AnnotationCanvasViewport.swift`. Linux has no CoreGraphics module, so the script compiles copies that import Foundation instead.
- The generated render-state sources: `node scripts/update-render-state-sources.mjs` must leave `Upshot/StateRenderSource.swift` unchanged. After changing a file named in the `StateRender*Catalog.swift` files, run the generator and commit the result.

## Work that needs a Mac

- Type checking and building the app with `xcodebuild`, the UyuniLiveState tests (`swift test` in `Packages/UyuniLiveState`), and the other `scripts/check-*` and `scripts/verify-*` programs, which import AppKit, AVFoundation, Metal, or ScreenCaptureKit.
- Anything that runs the app: capture, recording, Quick Access, the editors, Settings, permission prompts, and screenshots of the interface.
- `.xcode-version` pins Xcode 26.4, which selects the `macos-27` Mac image. Its default Xcode built `Upshot Dev` cleanly; if a build fails on Xcode 27, retry with its Xcode 26.6 (`DEVELOPER_DIR=/Applications/Xcode_26.6.app/Contents/Developer`, after checking the path with `ls /Applications`), the closest to Xcode 26.4.
- Build `Upshot Dev` with `-derivedDataPath build-dd` and ad hoc signing (`CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO`).
- For interface iteration, use `scripts/macos_hot_reload.sh build`, `launch`, and `wait` as described in `docs/development.md` instead of rebuilding and relaunching after each method-body edit. Rebuild only after structural edits, then use the normal build for the final check.

## Screen Recording permission on a Mac satellite

Captures fail (`AutomationError` 1) until `Upshot Dev` has Screen Recording permission, and granting it in System Settings asks for an administrator password that the satellite's user does not have. Grant it once per Mac, before running any capture checks:

1. Build and launch `Upshot Dev`, then trigger one capture so it appears under System Settings, Privacy & Security, Screen & System Audio Recording.
2. Create a temporary admin on the disposable Mac, with the password kept in a mode 600 file and never printed: `umask 077; openssl rand -hex 18 > /tmp/upshot-admin-password; sudo -n sysadminctl -addUser upshotverify -password "$(cat /tmp/upshot-admin-password)" -admin`.
3. Turn on `Upshot Dev` in that pane, enter `upshotverify` and the password when macOS asks, and relaunch the app.
4. Check the screen after each step with `screencapture`, and confirm the grant with one `--cli --dev capture fullscreen` before the real checks.

A rebuild can change the ad hoc signature, so confirm the grant again after rebuilding.
