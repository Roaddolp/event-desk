Payment reminders — dummy-account test

Sunday 20:00 Asia/Manila = Sunday 12:00 UTC. GitHub's scheduled job may be delayed
or dropped under load; this is not an exact-time delivery guarantee. Runs delayed
past Sunday midnight do not send a catch-up email. No due-date/overdue claim is
inferred from inconsistent payment timing.

Eligible: submitted, not marked paid, active, not being deleted. A missing payment
record is unpaid. Recipients are the assigned encoder and supervisor members only,
further restricted by an explicit dummy-email allowlist. Old unpaid active batches
remain eligible on subsequent Sundays. Proof links and bank details are never sent.

GitHub Secrets needed (never commit or paste into chat):
- GMAIL_SENDER: sender Gmail address, with 2-Step Verification/App Password support.
- GMAIL_APP_PASSWORD: Gmail app password, not the normal account password.
- PAYMENT_TEST_RECIPIENTS: comma-separated dummy account emails already registered
  as the encoder/supervisor. No fallback to arbitrary real recipient addresses.
Existing database password and pooler variables are reused.

GitHub Actions variable PAYMENT_REMINDERS_ENABLED must remain unset/false until
sender/allowlist are reviewed. Manual workflow runs default to dry-run. Dry-run
reads eligibility but does not contact Gmail, send emails or reserve delivery logs.
Scheduled runs are disabled unless the variable is true. Manual actual sends also
require the variable plus dry_run=false and the Sunday evening window.

Worker reserves each batch/recipient/Sunday before SMTP. Automatic attempts are
at-most-once per key, not exactly-once delivery: ambiguous failures/crashes are not
automatically retried, avoiding duplicate messages. A sent status means SMTP
accepted the message, not that it reached the inbox. Failures can use manual
follow-up. Paid/archive state is rechecked under row locks before SMTP.

The app's encoder follow-up opens an editable mailto draft addressed to supervisor
accounts, or copies the message. The user reviews and sends it in their mail app.
It does not trigger the automatic worker or claim the email was sent.

Keep the existing $0 GitHub Actions spending budget and free service plans.
No actual email has been sent by local tests. Live SMTP authentication, inbox
delivery, allowlist configuration and scheduled timing require later verification.

Database certificate setup:
Download the server root certificate from Supabase Dashboard > Database Settings > SSL Configuration.
Open the downloaded certificate in a text editor and save its complete PEM contents
(including BEGIN CERTIFICATE and END CERTIFICATE) as GitHub Actions secret SUPABASE_DB_CA_CERT.
The reminder worker validates the PEM before connecting and uses it as the trusted
CA with certificate and hostname verification enabled. Missing/invalid certificates
stop the worker before any database connection or email. Never disable TLS verification.
Rerun the workflow on main with dry_run checked after saving the secret.

Manual dummy test (available any day):
Wait for migration 016 to deploy. Run the reminder workflow on main, check
send_dummy_test_email and uncheck dry_run. This does not require or enable
PAYMENT_REMINDERS_ENABLED. Only the exact isolated unpaid email-test fixture
with dummy_only=true is eligible, still intersected with member emails and the
PAYMENT_TEST_RECIPIENTS allowlist (maximum two recipients). The subject says
[DUMMY TEST]. One attempt per fixture/recipient/Philippine date; rerunning the same
day skips existing attempts, including uncertain attempts. Test delivery records
use a separate kind and cannot consume Sunday reminder attempts. The app shows
scheduled delivery status only. No SMTP connection is made by dry runs.
Regular Sunday scheduling and enablement are unchanged.

Troubleshooting Gmail: choose check_gmail_login_only=true in a manual run.
This takes priority over send inputs, checks Gmail authentication without submitting
a message, and does not access the database or alter prior delivery attempts.
Errors report fixed codes only; never raw provider responses or addresses.
Do not reset uncertain send attempts to retry. Check inbox/spam first.
