begin;
create table public.ed_v1_payment_reminders(id uuid primary key default gen_random_uuid(),batch_id uuid not null references public.ed_v1_batches(id) on delete cascade,recipient_id uuid not null references auth.users(id),sunday date not null,status text not null check(status in ('attempting','sent','skipped','uncertain')),attempted_at timestamptz not null default now(),sent_at timestamptz,unique(batch_id,recipient_id,sunday));
alter table public.ed_v1_payment_reminders enable row level security;
revoke all on public.ed_v1_payment_reminders from public,anon,authenticated;
grant select on public.ed_v1_payment_reminders to authenticated;
create policy payment_reminder_read on public.ed_v1_payment_reminders for select to authenticated using(exists(select 1 from public.ed_v1_batches b where b.id=batch_id));
-- Only the background worker's database connection may write delivery records.
create function public.ed_v1_payment_followup_contacts(p_batch uuid) returns table(email text) language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.ed_v1_batches b join public.ed_test_members m on m.user_id=auth.uid() where b.id=p_batch and b.assigned_to=m.user_id and m.role='encoder') then raise exception 'Assigned encoder only' using errcode='42501';end if;
 return query select u.email::text from public.ed_test_members m join auth.users u on u.id=m.user_id where m.role='supervisor' and u.email is not null;
end $$;
revoke all on function public.ed_v1_payment_followup_contacts(uuid) from public,anon,authenticated;
grant execute on function public.ed_v1_payment_followup_contacts(uuid) to authenticated;
commit;
