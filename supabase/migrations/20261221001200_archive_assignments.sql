begin;
alter table public.ed_v1_batches add column archived_at timestamptz,add column archived_by uuid references auth.users(id);
create table public.ed_v1_assignment_history(id uuid primary key default gen_random_uuid(),batch_id uuid not null references public.ed_v1_batches(id),actor_id uuid not null references auth.users(id),action text not null check(action in ('archive','restore')),created_at timestamptz not null default now());
alter table public.ed_v1_assignment_history enable row level security;
revoke all on public.ed_v1_assignment_history from public,anon,authenticated;
grant select on public.ed_v1_assignment_history to authenticated;
create policy assignment_history_read on public.ed_v1_assignment_history for select to authenticated using(exists(select 1 from public.ed_v1_batches b where b.id=batch_id));
create function public.ed_v1_archive_assignment(p_batch uuid,p_archive boolean,p_expected_archived boolean) returns void language plpgsql security definer set search_path='' as $$
declare b public.ed_v1_batches;
begin
 if not exists(select 1 from public.ed_test_members where user_id=auth.uid() and role='supervisor') then raise exception 'Supervisor only' using errcode='42501';end if;
 select * into b from public.ed_v1_batches where id=p_batch for update;
 if not found then raise exception 'Assignment unavailable';end if;
 if p_archive is null or p_expected_archived is null or (b.archived_at is not null)<>p_expected_archived then raise exception 'Assignment changed; refresh before retrying';end if;
 if (b.archived_at is not null)=p_archive then raise exception 'Assignment already has this archive status';end if;
 update public.ed_v1_batches set archived_at=case when p_archive then now() else null end,archived_by=case when p_archive then auth.uid() else null end where id=p_batch;
 insert into public.ed_v1_assignment_history(batch_id,actor_id,action) values(p_batch,auth.uid(),case when p_archive then 'archive' else 'restore' end);
end $$;
revoke all on function public.ed_v1_archive_assignment(uuid,boolean,boolean) from public,anon,authenticated;
grant execute on function public.ed_v1_archive_assignment(uuid,boolean,boolean) to authenticated;
create function public.ed_v1_guard_archived_assignment() returns trigger language plpgsql security definer set search_path='' as $$
declare batch uuid;stamp timestamptz;
begin
 if tg_table_name in ('ed_v1_events','ed_v1_payments') then batch=new.batch_id;
 else select batch_id into batch from public.ed_v1_events where id=new.event_id;end if;
 select archived_at into stamp from public.ed_v1_batches where id=batch for update;
 if stamp is not null then raise exception 'Archived assignment is read-only. Ask your supervisor to restore it.';end if;
 return new;
end $$;
revoke all on function public.ed_v1_guard_archived_assignment() from public,anon,authenticated;
create trigger a_archive_guard before insert or update on public.ed_v1_events for each row execute function public.ed_v1_guard_archived_assignment();
create trigger a_archive_guard before insert or update on public.ed_v1_payments for each row execute function public.ed_v1_guard_archived_assignment();
create trigger a_archive_guard before insert or update on public.ed_v1_corrections for each row execute function public.ed_v1_guard_archived_assignment();
create trigger a_archive_guard before insert or update on public.ed_v1_publications for each row execute function public.ed_v1_guard_archived_assignment();
drop policy encoder_upload_payment_proof on storage.objects;
create policy encoder_upload_payment_proof on storage.objects for insert to authenticated with check(bucket_id='event-desk-payment-proofs' and exists(select 1 from public.ed_v1_batches b join public.ed_test_members m on m.user_id=b.assigned_to where b.archived_at is null and b.assigned_to=auth.uid() and m.role='encoder' and split_part(name,'/',1)=b.id::text));
commit;
