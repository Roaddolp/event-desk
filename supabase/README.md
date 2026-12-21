Database changes now live in migrations/ as timestamped SQL files.

The first migration adopts the existing development database after checking key
objects and row security. It does not replay manual scripts 001/002, change event
records, or claim a complete schema comparison. It is not a fresh-database bootstrap.
The original SQL files remain historical references, not automatically executed.
The optional 003 dummy fixture is never run by deployment.

On main: app tests and build must pass, then pending migrations apply through the
IPv4 Session pooler, then Cloudflare deploys. Failure stops subsequent steps.
Applied migrations must not be edited: add a new timestamped file for each change.
No reset, automatic rollback, seed, or configuration push is performed. A database
change can succeed before a later site deployment fails; prefer additive changes
compatible with the previous app version. Credentials stay in GitHub Secrets.
