---
review_status: unreviewed
approval_status: task authorized; document not individually reviewed
---

# Library Metadata Repair

Environment report 1828 remains open. Installation is paused pending native verification and Astra's decision on three currently searchable screenshots that the conservative migration would defer.

The subsequent historical-search decision was rejected under the human timing requirement. Decision-dependent implementation and verification are paused pending a new decision. The provisional historical-search code is unverified and uninstalled.

## Preserved Data

The library-index backup at `~/Library/Application Support/Upshot/Library Index Backups/report_1828_20261227_1528/Library Index` contains 3,740 files and 1,868 valid analysis records. The original live analysis-file dates supply migration evidence. Backup-copy dates are not used.

The installed app remains available with `libraryAnalyzeCaptures` disabled in preferences and configuration. Installation must restore both values with the app closed. The existing application backups remain retained.

## Implementation

Metadata writes stage the original modification date before replacement, reject obsolete analysis fingerprints, and serialize with screenshot save transactions. Write failures and skipped replacements no longer emit successful metadata-write events.

The migration preserves valid analysis. Inferred reuse requires matching embedded metadata, dimensions, original index save time, capture identity, and one corroborating metadata-write event. Later file status changes and conflicting events reject inferred reuse. Inferred provenance is retained, and only the index is updated.

Ambiguous analysis is preserved in a persisted deferred state. It is withheld from current search and Markdown results until explicit single-capture recognition or a subsequent file change. Explicit overlapping requests share a result; unsuccessful requests permit a later explicit retry. Recognition failures on changed images do not copy previous text or model fields into the changed image's analysis.

Original image exports retain their existing embedded metadata. Explicit stored-metadata requests return embedded fields without recognition. Deferred text is not promoted into current analysis through either interface.

## Pending Execution

Linux execution passed the full source syntax parse, transactional screenshot save scenarios, 361 editor camera assertions, and render-state source regeneration parity.

The read-only native audit of 1,858 present screenshots exited successfully. It classified 1,817 for inferred reuse and 38 for targeted recognition. The remaining three were deferred and all three currently have searchable text. No records were already current. The audit returned aggregate numbers without screenshot text or filenames; Operations Lead verified that the index was unchanged. Installation remains paused because the affected search count is positive.

The earlier native execution passed twelve generated-image scenarios, including preserved modification dates and concurrent edit protection. Its complete development-app build succeeded. The runtime sequence then failed in the process-inspection script before completing application verification. Recovery of the owned development app and its original preferences is queued independently.

An isolated development-app run will exercise explicit recognition requests and confirm that refreshes and a second start do not repeat completed work.

Final execution results and installation evidence remain pending.
