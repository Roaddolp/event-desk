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
No reset, automatic rollback, seed, or configuration push is performed. A database
change can succeed before a later site deployment fails; prefer additive changes
compatible with the previous app version. Credentials stay in GitHub Secrets.
