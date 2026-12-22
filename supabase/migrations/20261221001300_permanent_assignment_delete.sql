begin;
alter table public.ed_v1_batches add column deletion_started_at timestamptz;
-- Serialize proof metadata inserts with archive/deletion so late uploads cannot
-- create unlinked files after the cleanup inventory was taken.
create function public.ed_v1_guard_proof_upload() returns trigger language plpgsql security definer set search_path='' as $$
declare stamp timestamptz;
begin
 select archived_at into stamp from public.ed_v1_batches where id::text=split_part(new.name,'/',1) for update;
 if not found or stamp is not null then raise exception 'Proof uploads require an active assignment';end if;
 return new;
end $$;
revoke all on function public.ed_v1_guard_proof_upload() from public,anon,authenticated;
create trigger event_desk_proof_upload_guard before insert on storage.objects for each row when(new.bucket_id='event-desk-payment-proofs') execute function public.ed_v1_guard_proof_upload();
create function public.ed_v1_guard_delete_restore() returns trigger language plpgsql security definer set search_path='' as $$begin if old.deletion_started_at is not null and new.archived_at is null then raise exception 'Permanent deletion started. Retry deletion to finish proof cleanup.';end if;return new;end $$;
revoke all on function public.ed_v1_guard_delete_restore() from public,anon,authenticated;
create trigger guard_delete_restore before update on public.ed_v1_batches for each row execute function public.ed_v1_guard_delete_restore();
create function public.ed_v1_delete_assignment(p_batch uuid,p_action text,p_confirmation text default '') returns jsonb language plpgsql security definer set search_path='' as $$
declare b public.ed_v1_batches;files jsonb;result jsonb;
begin
 if not exists(select 1 from public.ed_test_members where user_id=auth.uid() and role='supervisor') then raise exception 'Supervisor only' using errcode='42501';end if;
 select * into b from public.ed_v1_batches where id=p_batch for update;
 if not found then raise exception 'Assignment unavailable. Refresh to verify its current state.';end if;
 if b.archived_at is null then raise exception 'Archive the assignment before permanent deletion';end if;
 select coalesce(jsonb_agg(name),'[]'::jsonb) into files from storage.objects where bucket_id='event-desk-payment-proofs' and split_part(name,'/',1)=p_batch::text;
 result=jsonb_build_object('events',(select count(*) from public.ed_v1_events where batch_id=p_batch),'corrections',(select count(*) from public.ed_v1_corrections c join public.ed_v1_events e on e.id=c.event_id where e.batch_id=p_batch),'review_history',(select count(*) from public.ed_v1_review_history h join public.ed_v1_events e on e.id=h.event_id where e.batch_id=p_batch),'publications',(select count(*) from public.ed_v1_publications p join public.ed_v1_events e on e.id=p.event_id where e.batch_id=p_batch),'payments',(select count(*) from public.ed_v1_payments where batch_id=p_batch),'payment_history',(select count(*) from public.ed_v1_payment_history where batch_id=p_batch),'proofs',jsonb_array_length(files),'proof_paths',files);
 if p_action='preview' then return result;end if;
 if p_confirmation is distinct from b.label then raise exception 'Type the exact assignment name to confirm permanent deletion';end if;
 if p_action='start' then
  update public.ed_v1_batches set deletion_started_at=coalesce(deletion_started_at,now()) where id=p_batch;
  return result;
 elsif p_action='finish' then
  if b.deletion_started_at is null then raise exception 'Confirm permanent deletion first';end if;
  if jsonb_array_length(files)>0 then raise exception 'Proof cleanup incomplete. Retry permanent deletion.';end if;
  delete from public.ed_v1_corrections where event_id in(select id from public.ed_v1_events where batch_id=p_batch);
  delete from public.ed_v1_review_history where event_id in(select id from public.ed_v1_events where batch_id=p_batch);
  delete from public.ed_v1_publications where event_id in(select id from public.ed_v1_events where batch_id=p_batch);
  delete from public.ed_v1_payment_history where batch_id=p_batch;
  delete from public.ed_v1_payments where batch_id=p_batch;
  delete from public.ed_v1_assignment_history where batch_id=p_batch;
  delete from public.ed_v1_events where batch_id=p_batch;
  delete from public.ed_v1_batches where id=p_batch;
  return jsonb_build_object('deleted',true);
 else raise exception 'Unknown deletion action';end if;
end $$;
revoke all on function public.ed_v1_delete_assignment(uuid,text,text) from public,anon,authenticated;
grant execute on function public.ed_v1_delete_assignment(uuid,text,text) to authenticated;
create policy delete_assignment_proofs on storage.objects for delete to authenticated using(bucket_id='event-desk-payment-proofs' and exists(select 1 from public.ed_v1_batches b join public.ed_test_members m on m.user_id=auth.uid() where m.role='supervisor' and b.archived_at is not null and b.deletion_started_at is not null and split_part(name,'/',1)=b.id::text));
create policy read_delete_assignment_proofs on storage.objects for select to authenticated using(bucket_id='event-desk-payment-proofs' and exists(select 1 from public.ed_v1_batches b join public.ed_test_members m on m.user_id=auth.uid() where m.role='supervisor' and b.archived_at is not null and b.deletion_started_at is not null and split_part(name,'/',1)=b.id::text));
commit;
