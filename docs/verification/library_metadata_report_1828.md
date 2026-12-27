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

Previously searchable fields from the three audited deferred captures are staged separately as unverified historical search, preserving database field boundaries and aliases alongside the original "Library" display forms. They remain excluded from current output, snippets, highlights, filters, model inputs, Markdown, and image writes. Each field retires only after its authoritative replacement is validated and saved; a known edit, replacement, removal, or ownership mismatch invalidates all prior fields. Recognition completion and outstanding historical fields are tracked independently. The audited cohort bounds one automatic recognition attempt per eligible identity under existing settings, and durable attempt states prevent repetition after failure, interruption, or an explicit request.

Import failures block search replacement and return a recoverable unavailable result. Source identities are revalidated before publication. Prospective pixel fingerprints can preserve trusted fresh recognition across subsequent metadata-only identity changes; they do not certify historical pixel equality.

Original exports retain embedded metadata, and explicit metadata requests return those stored fields without recognition; neither interface promotes deferred text into current analysis.

## Execution Evidence and Remaining Work

Linux execution passed the complete source syntax parse, transactional screenshot save scenarios, 361 editor camera assertions, and render-state source regeneration parity for the historical-field implementation.

Earlier native execution passed seventeen scenarios using generated images, Vision recognition, filesystem transactions, and SQLite. Those results cover the preceding OCR-only historical implementation and do not verify the new per-field behavior. The following application run passed CLI provenance, recoverable search errors, overlapping explicit requests, failed retries, and automatic empty and targeted recognition. It then exposed an explicit recognition failure after same-date replacement. That request path is corrected and awaits a complete application rerun.

Read-only comparison of the preceding candidate preserved all 166,082 prior capture–term pairs across 1,817 inferred captures. The 38 targeted captures retained 594 of 3,116 pairs, withdrawing 2,522 across all 38. The three deferred captures retained 202 of 247 pairs, losing 45 across all three, with no deferred OCR loss. Astra rejected those deferred losses. Targeted withdrawals require reconciliation by concrete invalidation reason; an existing edit flag or a general history-update date does not establish edit timing. Fresh recognition and classification cannot guarantee that previously removed words return. A further read-only timing inventory found all 38 edited entries had saved analyses, matching owner paths, valid fingerprints, and annotation documents. Every annotation-document modification date was no later than both the saved-analysis date and the original fingerprint time. No audited input changed during that inventory. Those dates do not prove pixel equality or establish later editing. Astra accepts temporary, reversible withholding of unsupported fields while the 2,522 missing targeted pairs remain explicitly unresolved. Permanent removal based only on the edit flag and blanket historical restoration remain rejected. The production edit guard is unchanged. A separate diagnostic selects the exact 38 prior audited identities, splits annotation dates into earlier, near-tied, and later groups at one-millisecond precision, and evaluates the remaining repair conditions with actual flags preserved in an isolated copy. It also counts missing, changed, mismatched, and ambiguous inputs and separates current matches from unsupported generation origins. Its synthetic WAL execution and edited, cropped, redacted, and hyphenated-query cases are queued. A stable local counts-only result is required before installation.

Audit execution verified cleanup after success and cancellation. Generated WAL success and induced failure also removed all private copies. The supplementary query now materializes intermediate term sets and indexes capture/term lookup; generated cases agreed with the prior query for all four groups, repeated terms, and cross-field retention. The new auditor adds gains, invalidation reasons, and skipped-record counts. Its native build and expanded WAL cases passed, retaining all generated search terms and verifying private-copy removal after success and induced failure. The executable fingerprint matched after transfer to the local Mac. The corrected local comparison completed before recognition: all 247 prior pairs across the three deferred captures and all 166,082 inferred pairs remained. Each group gained zero terms, and no records were skipped. The 38 targeted captures still lost 2,522 pairs; every reported reason was the edit flag with unknown timing. Cleanup succeeded, Operations Lead verified the history digest was unchanged, and Astra received the result for the ongoing reassessment.

Native execution passed all eighteen scenarios, including original field aliases and boundaries, mixed current and historical content, authoritative empty OCR, restart, and state updates when only descriptions remain. The complete development app built successfully. The queued application sequence adds historical titles, keywords, descriptions, and labels to the earlier runtime scenarios, verifies completed OCR is not labeled pending, and retains outstanding descriptions across restarts without another automatic read. A subsequent render-fixture addition covers completed OCR alongside outstanding historical fields; the addition passed Linux verification. Its native build is queued after successful application runtime, and the full native capture run depends on that build succeeding.

Controlled native classification passed eight image, empty-result, text, fallback, failure, refusal, cancellation, and unavailable-model cases. Text-only outcomes retained historical image fields; valid image output retired its corresponding fields. Failed, refused, cancelled, and unavailable outcomes retained outstanding history. These cases supplied generation responses at the model boundary and used a FoundationModels error for the refusal.

Remaining acceptance includes fault-injected visual measurements, both search interfaces, unchanged exports, revised native render fixtures, and installed-app classification and permission evidence. Capture uses the existing approved capture application on the rented Mac with generated data. Installation remains paused, and environment reports 1791 and 1828 remain open.
