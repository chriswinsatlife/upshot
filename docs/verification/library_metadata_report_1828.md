---
review_status: unreviewed
approval_status: task authorized; document not individually reviewed
---

# Library Metadata Repair

Environment report 1828 remains open. Installation is paused pending native verification and a comparison of actual searchable terms across the corrected candidate.

The earlier historical-search decision was rejected under the human timing requirement. Astra's reassessment permits implementation and isolated verification to resume. The revised historical-search code is unverified and uninstalled.

## Preserved Data

The library-index backup at `~/Library/Application Support/Upshot/Library Index Backups/report_1828_20261227_1528/Library Index` contains 3,740 files and 1,868 valid analysis records. The original live analysis-file dates supply migration evidence. Backup-copy dates are not used.

The installed app remains available with `libraryAnalyzeCaptures` disabled in preferences and configuration. Installation must restore both values with the app closed. The existing application backups remain retained.

## Implementation

Metadata writes stage the original modification date before replacement, reject obsolete analysis fingerprints, and serialize with screenshot save transactions. Write failures and skipped replacements no longer emit successful metadata-write events.

The migration preserves valid analysis. Inferred reuse requires matching embedded metadata, dimensions, original index save time, capture identity, and one corroborating metadata-write event. Later file status changes and conflicting events reject inferred reuse. Inferred provenance is retained, and only the index is updated.

Previously searchable text from the three audited deferred captures is staged separately as unverified historical search. It remains excluded from current OCR and Markdown. The audited cohort bounds one automatic recognition attempt per eligible identity, including the 38 targeted captures. Attempt states persist before recognition and prevent automatic repetition after interruption or failure. Historical lookup retires only after a durable fresh result or a known identity invalidation.

Import failures block search replacement and return a recoverable unavailable result. Source identities are revalidated before publication. Prospective pixel fingerprints can preserve trusted fresh recognition across subsequent metadata-only identity changes; they do not certify historical pixel equality.

Original image exports retain their existing embedded metadata. Explicit stored-metadata requests return embedded fields without recognition. Deferred text is not promoted into current analysis through either interface.

## Pending Execution

Linux execution passed the full source syntax parse, transactional screenshot save scenarios, 361 editor camera assertions, and render-state source regeneration parity.

The earlier read-only native audit of 1,858 present screenshots exited successfully. It classified 1,817 for inferred reuse and 38 for targeted recognition. The remaining three were deferred and all three currently have searchable text. No records were already current. The audit returned aggregate numbers without screenshot text or filenames; Operations Lead verified that the index was unchanged. That audit counted nonempty OCR fields rather than comparing searchable terms. The corrected candidate requires a new term comparison for every group, separating known invalidation from unexplained loss.

The earlier native execution passed twelve generated-image scenarios, including preserved modification dates and concurrent edit protection. Its complete development-app build succeeded. The runtime sequence then failed in the process-inspection script before completing application verification. Recovery of the owned development app and its original preferences is queued independently.

An isolated development-app run will exercise explicit recognition requests and confirm that refreshes and a second start do not repeat completed work.

Final execution results and installation evidence remain pending.
