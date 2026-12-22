-- Retire email access without deleting business records or historical attempts.
-- The sender workflow and app email controls are removed in the same release.
begin;
revoke all on function public.ed_v1_payment_followup_contacts(uuid) from public,anon,authenticated;
revoke all on public.ed_v1_payment_reminders from public,anon,authenticated;
commit;
