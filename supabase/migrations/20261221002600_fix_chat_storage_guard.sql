begin;
-- Storage authorizes the caller under RLS, then persists/removes object rows
-- using its privileged connection. That final write need not have auth.uid().
-- Keep caller authorization in the existing RLS policies. This trigger enforces
-- reservation integrity and serializes writes with sending/assignment deletion.
create or replace function public.ed_v1_guard_chat_file() returns trigger language plpgsql security definer set search_path='' as $$
declare a public.ed_v1_chat_attachments;t public.ed_v1_chat_threads;b public.ed_v1_batches;file_path text;linked boolean;
begin
 file_path=case when tg_op='DELETE' then old.name else new.name end;
 select * into a from public.ed_v1_chat_attachments where path=file_path;
 if not found then raise exception 'Reserve this attachment first';end if;
 select * into t from public.ed_v1_chat_threads where id=a.thread_id;
 if t.batch_id is not null then select * into b from public.ed_v1_batches where id=t.batch_id for update;end if;
 perform 1 from public.ed_v1_chat_threads where id=a.thread_id for update;
 select exists(select 1 from public.ed_v1_chat_messages where attachment_id=a.id) into linked;
 if tg_op='DELETE' then
  if linked and (b.id is null or b.archived_at is null or b.deletion_started_at is null) then raise exception 'A sent attachment cannot be removed';end if;
  return old;
 end if;
 if linked then raise exception 'A sent attachment cannot be overwritten';end if;
 if t.id is null or (t.batch_id is not null and (b.id is null or b.deletion_started_at is not null or b.assigned_to<>t.encoder_id)) then raise exception 'Assignment unavailable';end if;
 if not exists(select 1 from public.ed_test_members where user_id=t.encoder_id and role='encoder') or not exists(select 1 from public.ed_test_members where user_id=a.sender_id and (role='supervisor' or (role='encoder' and user_id=t.encoder_id))) then raise exception 'Attachment unavailable' using errcode='42501';end if;
 return new;
end $$;
commit;
