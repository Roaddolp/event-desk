Database changes now live in migrations/ as timestamped SQL files.

The first migration adopts the existing development database after checking key
objects and row security. It does not replay manual scripts 001/002, change event
records, or claim a complete schema comparison. It is not a fresh-database bootstrap.
The original SQL files remain historical references, not automatically executed.
The optional 003 dummy fixture is never run by deployment.

On main: app tests and build must pass, then pending migrations apply through the
IPv4 Session pooler, then Cloudflare deploys. Failure stops subsequent steps.
Applied migrations must not be edited: add a new timestamped file for each change.
The event-review migration adds supervisor approval/required change feedback,
private encoder corrections, per-event resubmission and append-only review history.
The original submitted content stays visible while corrections are saved privately.
Submitted events retain status=submitted; review_state tracks the review outcome.
City cannot change in a correction, preserving the five-per-city assignment.
History stores the reviewed snapshot; records are not automatically published.
Weekly assignments are created through a supervisor-only function. Encoder choices
come from existing memberships. Creation locks the encoder membership row and
rejects overlapping inclusive date ranges. New batches have no events and remain
development-only. Existing batches are not edited or deleted. The batch selector
labels a batch Completed when all 40 events are approved; otherwise it is Active.

Payments: one record per batch, encoder-owned editing, supervisor read-only.
Paid requires a positive amount, currency, date received and a stored proof.
The private proof bucket accepts JPG/PNG/PDF up to 5 MB. Unique upload names avoid
overwriting existing proofs. Proof viewing uses 60-second signed links; anyone
holding that link can read it until expiry. Do not share links outside the team.
Save retries retain an uploaded path, but interrupted uploads may leave unlinked
files; cleanup and proof deletion are not automated. Previous files and payment
snapshots are preserved. No external transfers or notifications are performed.
Local tests simulate the Storage catalog/RLS; actual hosted upload enforcement and
signed-link behavior must be checked with dummy files after deployment.

Navigation separates Dashboard summaries, Events/reviews, Payments, and supervisor
Assignments. The progress RPC exposes only per-city aggregate counts, including
private-draft progress, to the assigned encoder or supervisor. Draft contents stay
protected by existing event RLS. Percentages use the forty-event assignment target.
Payments are now PHP-only; migration stops if a foreign-currency record exists
rather than relabeling its amount. Existing PHP amounts and proof paths are retained.

Facebook page links are shared per city across assignments. Existing members may
read links; only supervisors can add/edit/archive/restore via the version-checked
RPC. Duplicate city/URL pairs and non-HTTPS-facebook.com URLs are rejected. Archive
is reversible; links are not deleted. This is a reference list, not a publishing
integration, and does not verify whether a URL points to an actual Facebook page.

Archive/restore: supervisor-only, with an expected-state check and audit entries.
Archived assignments remain readable but reject event, correction, review,
publication and payment writes through database triggers; the proof upload policy
also requires an active assignment. Existing files remain readable to authorized
accounts. Archive does not release the date range for duplicate assignment creation.
Restore retains event/payment/review statuses and re-enables the same permissions.
No permanent deletion or proof cleanup is part of archive/restore.

Permanent deletion is a separate supervisor-only flow for archived assignments.
Preview reports affected records and all bucket objects under the batch prefix,
including unlinked uploads. Exact-name confirmation starts deletion, locks out
restore, and enables supervisor Storage API cleanup for that prefix only. The
frontend removes files in chunks, then finalizes database deletion transactionally
only if no proof objects remain. Failed cleanup leaves an archived deletion-in-
progress assignment for retry; it cannot be rolled back after files were removed.
No proof bytes are deleted by SQL. Storage API performs file cleanup. Original
Facebook reference links and other assignments are not touched. The local test
fixture validates metadata/RLS and interruption retry; hosted file removal still
needs a disposable dummy-file test. Platform backup retention is outside app undo.
Archive tabs are shown in supervisor Assignments and encoder Event drafts only.
No reset, automatic rollback, seed, or configuration push is performed. A database
change can succeed before a later site deployment fails; prefer additive changes
compatible with the previous app version. Credentials stay in GitHub Secrets.
