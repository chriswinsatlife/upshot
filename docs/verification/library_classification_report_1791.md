---
review_status: unreviewed
approval_status: task authorized; document not individually reviewed
---

# Library Classification Verification

Environment report 1791 remains open for an actual combined fallback event from the installed application. The corrected source is installed and controlled execution passed; the current installed observation contains no fallback event.

## Behavior

[CaptureLibraryAnalyzer.swift](../../Upshot/CaptureLibraryAnalyzer.swift) records an image request error and the final text fallback disposition together in `capture_library_image_classification_fallback`. The disposition is `succeeded`, `failed`, or `skipped_safety_refusal`. `capture_library_classification_failed` records unsuccessful classification after the available permitted attempts finish.

Safety refusals and cancellation stop automatic fallback. Successful text classification retains its title and keywords. Declined classifications remain declined when text recognition runs again for the same capture fingerprint. [CaptureLibraryIndex.swift](../../Upshot/CaptureLibraryIndex.swift) excludes those results from automatic model requeueing.

## Execution Evidence

The isolated macOS verification compiled the classification control flow extracted directly from the application source. Generation responses were supplied at the model boundary; the refusal used a FoundationModels error type. The probe executed image success, text success, successful fallback, unsuccessful fallback, safety refusal, and cancellation. It asserted final classification values, request sequences, and emitted events.

A second run also executed the extracted recognition preservation and queue admission logic. It verified that the same capture retains its decline, changed capture content can be classified, fresh captures can be classified, and successful text results survive recognition without requeueing.

The final output contained:

- `PASS recognition_reread_preserves_decline_and_success`
- `PASS success`
- `PASS text`
- `PASS fallback`
- `PASS failed`
- `PASS safety`
- `PASS cancel`

Additional native execution of the current classification flow passed eight controlled cases: image success, successful empty image output, text success, text fallback after an image error, unsuccessful classification, safety refusal, cancellation, and unavailable model. The generated analyses retained historical image fields after text-only results and retained all outstanding history after failure, refusal, cancellation, or model unavailability. Successful image output retired its corresponding historical fields. The refusal used a FoundationModels guardrail error and made one image request without a text retry. Generation responses were supplied at the model boundary.

Both macOS verification runs exited successfully. The complete Upshot Dev build also exited successfully and emitted `BUILD SUCCEEDED`. The build used the development bundle identifier with ad hoc signing.

Linux verification parsed the modified Swift files, passed screenshot save transaction scenarios, passed 361 editor camera assertions, and confirmed that regenerating render-state source locations preserved the existing file exactly. The Linux setup now installs the Swift dependency `libcurl4-openssl-dev`.

The five library entries associated with the reported image refusals were inspected read-only. All five retained model classification, titles, and keywords, with no recorded model decline. Their missing image-only fields were preserved without resubmission.

The regular Upshot application was updated locally to build 1798383853, notarized, and launched successfully. Its designated signing requirement and parsed entitlements match the previous installation. A verified copy of the previous app remains in the Application Backups directory inside Upshot application support data. Nothing was published.

The installed app completed a bounded capture without a Quick Access overlay. Its log recorded `capture_context_probed` with `accessibility_trusted="true"` and `accessibility_window_found="true"`. The installed capture operation succeeded without a permission dialog. Both temporary permission images were removed, and the installed app confirmed the original counts of 1,858 screenshots and 10 recordings.

During the metadata repair, Library analysis and the separate scheduled classification observation were paused. Build 1798446855 is now installed, with Library analysis enabled in both settings locations.

Earlier read-only inspection found two sessions identifying build 1798383853 and no image-fallback events. That observation supplied no installed fallback proof; the report remained open during the installation and analysis pause.

The controlled generation cases establish classification orchestration and event behavior; they do not represent new classification requests against the five existing captures.

## Installed observation on 28 December 2026

Build 1798446855 is installed from the verified final source. The installed-session log and copied-index native reconciliation show 41 original captures recognized once, zero additional old-capture recognition, zero old-capture image writes, and no pending reconciliation work. Both tested new screenshots fully decoded without changing their source files. The application was not restarted during this observation.

The installed observation recorded zero image-classification fallback events. No new combined fallback event or production safety refusal is claimed. Controlled supplied-outcome cases remain the evidence for those branches; report 1791 stays open for the requested actual combined-event log observation. Existing captures were not resubmitted to manufacture that event.

Installed evidence: [final verification](library_metadata_report_1828/final_installed_verification.json) and [completion receipt](library_metadata_report_1828/installed_completion_receipt.json). Metadata report 1828 is resolved; performance report 1984 remains a separate measure-only follow-up.
