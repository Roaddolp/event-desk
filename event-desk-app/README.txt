EVENT DESK v0.2 — BATCH SUBMISSION

SETUP (existing development project)
001-dashboard-drafts.sql is already installed. Run database/002-submit-batch.sql ONCE as a new SQL query. Do not rerun 001 or the old login setup. No existing drafts are deleted.
Optional: database/003-dummy-submission-fixture.sql creates a SEPARATE complete 40-event fictional batch. It does not overwrite the original assignment and rejects repeat creation.
Then upload event-desk-submission-upload.zip as a new production deployment in the EXISTING event-desk-workspacev1 Cloudflare Pages project. Keep the existing hosted authentication URLs. No hosted changes were executed automatically. No paid services added.

BEHAVIOR
Submit batch previews exactly 40 events, five per city, required title/source/description/venue/dates/categories, valid date range and no duplicate links. Database rechecks current record versions and completeness before submitting all 40 together. Incomplete or stale batches stay private. Submitted records become supervisor-readable and draft editing is locked. Submission is not approval.
Completeness does not verify event facts, family suitability, availability, editorial rules or source diversity. Review/return/comments come later.

TWO-ACCOUNT TEST
Encoder: refresh, open Submit batch on incomplete assignment. Confirmation must be blocked and missing details listed.
Select the separate fixture batch, if created, or complete five fictional events per city. Open preview, confirm, and wait for server confirmation.
Supervisor: Refresh records and select the same assignment. All 40 submitted records must appear and survive reload. Other private drafts stay hidden.
Encoder: reload; submitted status remains, editing and repeat submission are blocked.
If a request fails, refresh to verify server state before retrying. Never bypass permissions using a service-role key.

LOCAL PREVIEW
Double-click START-APP.cmd and keep its window open. http://127.0.0.1:4190/ uses the existing public project configuration. An unconfigured browser origin shows an in-memory demo; role switching and Load 40 demo events are demo-only, and refresh resets them. Connected mode uses actual Google identity and protected database roles.

VERIFICATION
Eight automated tests pass, including migrations 001 and 002 in a local PostgreSQL-compatible engine with simulated Supabase auth. Checks cover unauthorized/anonymous submission, incomplete/stale/invalid previews, direct status-update denial, atomic publication, repeat-submission rejection, locked edits/inserts and exact supervisor visibility.
Browser demo: incomplete confirmation blocked; 40-event preview and submission; supervisor sees 40/40; submitted fields disabled. TypeScript/Vite build passes. Hosted migration and two-account submission still require user verification. No simultaneous-connection race test or production-readiness claim.

NEXT MILESTONES
Supervisor assignments; review/comments/return/resubmit/history; payments/proofs; Facebook links; full backup/restore.
