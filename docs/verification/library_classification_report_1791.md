---
review_status: unreviewed
approval_status: task authorized; document not individually reviewed
---

# Library Classification Verification

Environment report 1791 is resolved in the implementation. Verification finished on December 27, 2026, at 9:22 a.m. EST.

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

Both macOS verification runs exited successfully. The complete Upshot Dev build also exited successfully and emitted `BUILD SUCCEEDED`. The build used the development bundle identifier with ad hoc signing.

Linux verification parsed the modified Swift files, passed screenshot save transaction scenarios, passed 361 editor camera assertions, and confirmed that regenerating render-state source locations preserved the existing file exactly. The Linux setup now installs the Swift dependency `libcurl4-openssl-dev`.

The five library entries associated with the reported image refusals were inspected read-only. All five retained model classification, titles, and keywords, with no recorded model decline. Their missing image-only fields were preserved without resubmission.

The installed regular Upshot application was not replaced. The controlled generation cases establish classification orchestration and event behavior; they do not represent new classification requests against the five existing captures.
