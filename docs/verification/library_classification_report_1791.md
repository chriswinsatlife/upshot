---
review_status: unreviewed
approval_status: task authorized; document not individually reviewed
---

# Library Classification Verification

Environment report 1791 remains open. Controlled execution and permission verification passed, while classification evidence from the installed application's log remains pending with the metadata repair.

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

Library analysis is paused in the installed app while environment report 1828 is repaired. The separate scheduled classification observation is paused. Classification log evidence remains pending and will be recorded with the metadata repair verification.

Read-only inspection of the retained application logs found two sessions identifying installed build 1798383853 and no image-fallback events in those sessions. That observation supplies no installed fallback proof. The report remains open while installation and analysis are paused.

The controlled generation cases establish classification orchestration and event behavior; they do not represent new classification requests against the five existing captures.
