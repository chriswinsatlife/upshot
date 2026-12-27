---
review_status: unreviewed
approval_status: task authorized; document not individually reviewed
---

# Library Metadata Repair

Environment report 1828 remains open, with installation paused until native verification and a comparison of actual searchable terms establish the corrected candidate's behavior.

Following rejection of the earlier decision under the human timing requirement, Astra's reassessment permits implementation and isolated verification to resume; the revised code remains unverified and uninstalled.

## Preserved Data

Backup at `~/Library/Application Support/Upshot/Library Index Backups/report_1828_20261227_1528/Library Index` contains 3,740 files and 1,868 valid analysis records; migration evidence uses original live analysis-file dates rather than backup-copy dates.

Upshot remains available with `libraryAnalyzeCaptures` disabled in preferences and configuration. Installation restores both values with the app closed, retaining the existing application backups.

## Implementation

Metadata writes stage the original modification date before replacement, reject obsolete analysis fingerprints, and serialize with screenshot save transactions. Write failures and skipped replacements no longer emit successful metadata-write events.

The migration preserves valid analysis. Inferred reuse requires matching embedded metadata, dimensions, original index save time, capture identity, and one corroborating metadata-write event. Later file status changes and conflicting events reject inferred reuse. Inferred provenance is retained, and only the index is updated.

Previously searchable text from the three audited deferred captures is staged separately as unverified historical search. It remains excluded from current OCR and Markdown. The audited cohort bounds one automatic recognition attempt per eligible identity, including the 38 targeted captures. Attempt states persist before recognition and prevent automatic repetition after interruption or failure. Historical lookup retires only after a durable fresh result or a known identity invalidation.

Import failures block search replacement and return a recoverable unavailable result. Source identities are revalidated before publication. Prospective pixel fingerprints can preserve trusted fresh recognition across subsequent metadata-only identity changes; they do not certify historical pixel equality.

Original exports retain embedded metadata, and explicit metadata requests return those stored fields without recognition; neither interface promotes deferred text into current analysis.

## Pending Execution

Linux execution passed the full source syntax parse, transactional screenshot save scenarios, 361 editor camera assertions, and render-state source regeneration parity. The final run includes the Library identity validation, search-availability correction, actor-cleanup declaration, and render-fixture additions; its application source matches the current candidate exactly.

The earlier read-only native audit of 1,858 present screenshots exited successfully. It classified 1,817 for inferred reuse and 38 for targeted recognition. The remaining three were deferred and all three currently have searchable text. No records were already current. The audit returned aggregate numbers without screenshot text or filenames; Operations Lead verified that the index was unchanged. That audit counted nonempty OCR fields rather than comparing searchable terms. The corrected candidate requires a new term comparison for every group, separating known invalidation from unexplained loss.

A generated SQLite probe verified the supplementary counts of removed terms by search field, including terms retained elsewhere in the same capture. Real-library preservation remains pending.

Generated-image execution on the earlier candidate passed twelve scenarios, including preserved modification dates and concurrent edit protection, and its complete development-app build succeeded. The runtime sequence then failed in the process-inspection script before completing application verification; recovery subsequently stopped the owned app and restored its original preferences.

The first staging verification stopped during compilation because its command omitted the existing visual-traits dependency. The corrected command reached a database-actor cleanup error under Swift concurrency enforcement. Database cleanup now runs on its actor executor, and native term-audit compilation passed.

The first local term comparison stopped while opening its read-only database copy, whose header retained WAL mode without the required side files. Operations Lead verified that the live library was unchanged and deleted the copy. The corrected auditor normalizes both completed snapshots to DELETE journaling; complete execution against a generated WAL source and cleanup after an induced secondary failure are queued. The runner restricts permissions, reports failing stages by name, and removes copied text after success or failure, retaining aggregate counts and the prepared cohort when its native phase succeeds. These changes remain pending execution.

The final runtime sequence covers disabled analysis, overlapping explicit requests, failed retries, durable interruption, successful empty recognition, skipped recognition, replacement with the same modification date, removal, reassignment, and repeated starts. This sequence remains pending execution. Source changes also validate analysis before Library text, category filters, highlights, and inspector fields are used, and invalidate search availability after a failed provenance-state update.

Generated Library render states now cover historical search pending and failed, with the inspector visible, plus the recoverable search-unavailable alert. Their native build is queued. Capture uses the existing approved capture application on the rented Mac; no desktop-driver installation or personal-library input is required.
