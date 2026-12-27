---
review_status: unreviewed
approval_status: task authorized; document not individually reviewed
---

# Library Metadata Repair

Environment report 1828 remains open, with installation paused until native verification and a comparison of actual searchable terms establish the corrected candidate's behavior.

Following rejection of the earlier decision under the human timing requirement, Astra's reassessment permits implementation and isolated verification to resume; the revised code remains unverified and uninstalled.

Astra's subsequent assessment rejects the 45 deferred losses and requires preserving every prior indexed field separately until that field has a source-validated, durably saved replacement. Withdrawal for targeted captures is acceptable only with substantiated source invalidation; the edit flag alone does not establish when editing occurred. The revised implementation separates indexed fields and "Library" display forms, tracks authoritative replacements, retains outstanding history alongside current OCR, and guards stale queued reads. It records concrete recognition reasons without treating uncertain timing as proof of a later edit. These additions require new native execution, a revised counts-only audit, and application verification. Installation remains paused.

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

Linux execution passed the full source syntax parse, transactional screenshot save scenarios, 361 editor camera assertions, and render-state source regeneration parity. The latest run includes the explicit replacement recognition correction and CLI edits. Native application verification remains pending.

The earlier read-only native audit of 1,858 present screenshots exited successfully. It classified 1,817 for inferred reuse and 38 for targeted recognition. The remaining three were deferred and all three currently have searchable text. No records were already current. The audit returned aggregate numbers without screenshot text or filenames; Operations Lead verified that the index was unchanged. That audit counted nonempty OCR fields rather than comparing searchable terms. The corrected candidate requires a new term comparison for every group, separating known invalidation from unexplained loss.

A generated SQLite probe verified the supplementary counts of removed terms by search field, including terms retained elsewhere in the same capture. The original supplementary query consumed a processor core without finishing promptly on the real library. Operations Lead cancelled that run; cleanup succeeded. Materializing its intermediate term sets and indexing capture/term lookup completed the replacement audit successfully. Generated current, inferred, deferred, and targeted cases produced identical results with both queries, including repeated terms and terms retained in another field. The indexed query still requires the complete generated WAL cleanup run.

Measured real-library results preserved all 166,082 terms across 1,817 inferred captures. The 38 targeted captures retained 594 of 3,116 terms, losing 2,522 terms across all 38 captures. The three deferred captures retained 202 of 247 terms, losing 45 terms across all three; no deferred OCR terms were lost. Those losses include previously searchable derived fields. Successful fresh OCR cannot guarantee that old OCR words return, and derived classification terms require separately eligible successful classification. Astra received the aggregate results to decide acceptable invalidation and required preservation. Installation remains paused pending that decision.

Execution with generated images, actual Vision recognition, filesystem transactions, and SQLite passed seventeen native scenarios on the corrected candidate. These cover metadata-only reuse, full source identities, concurrent edits, deferred search without current OCR or Markdown, interruption, observable refresh and provenance-update failures, save failures, and successful empty recognition. The following application build exposed one missing error-propagation marker in the CLI filters handler; that call is corrected and the app-level run is queued again.

Initial staging verification stopped during compilation because its command omitted the existing visual-traits dependency. The corrected command reached a database-actor cleanup error under Swift concurrency enforcement. Database cleanup now runs on its actor executor, and native term-audit compilation passed.

Opening the first local term comparison's read-only database copy failed because its header retained WAL mode without the required side files. Operations Lead verified that the live library was unchanged and deleted the copy. The corrected auditor normalizes both completed snapshots to DELETE journaling. Complete execution against a generated WAL source retained all five search terms, and an induced secondary failure returned a named stage and nonzero exit. Both runs verified removal of every private copy. The completed real-library audit also verified cleanup, retaining only aggregate output and the prepared identity cohort with restricted permissions.

Final runtime verification covers disabled analysis, overlapping explicit requests, failed retries, durable interruption, successful empty recognition, skipped recognition, replacement with the same modification date, removal, reassignment, and repeated starts. It also exercises CLI search, list, latest, and filters, including provenance labels and an induced index failure. Single-capture text output retains its file path and prints the provenance warning separately. This sequence remains pending execution.

Application compilation succeeded. The runtime sequence passed the CLI and recoverable-failure assertions, overlapping explicit requests, failed explicit retries, and automatic empty and targeted recognition without repeated work. It then rejected an explicit text request after a same-date image replacement because the request still treated the obsolete deferred identity as eligible. The request now removes invalid deferred state before choosing the recognition path. The full sequence must pass again before installation.

New "Library" render states cover historical search pending and failed, with the inspector visible, plus the recoverable search-unavailable alert. Capture uses the existing approved capture application on the rented Mac; no desktop-driver installation or personal-library input is required. The revised historical-field behavior requires an updated application build and render fixtures.
