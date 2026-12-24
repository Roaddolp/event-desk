begin;
alter table public.ed_v1_chat_messages add column deleted_at timestamptz,add column deleted_by uuid references auth.users(id),add column mentions_finalized boolean not null default false;
alter table public.ed_v1_chat_inbox add column change_version bigint not null default 0;
alter table public.ed_v1_notifications add column chat_message_id bigint references public.ed_v1_chat_messages(id) on delete set null;
create table public.ed_v1_chat_mentions(message_id bigint references public.ed_v1_chat_messages(id) on delete cascade,recipient_id uuid references auth.users(id),primary key(message_id,recipient_id));
alter table public.ed_v1_chat_mentions enable row level security;
revoke all on public.ed_v1_chat_mentions from public,anon,authenticated;
-- Retire ordinary unread bell alerts without generating replacement alerts.
update public.ed_v1_notifications set read_at=coalesce(read_at,now()) where kind='chat_message';
create or replace function public.ed_v1_chat_signal() returns trigger language plpgsql security definer set search_path='' as $$
declare t public.ed_v1_chat_threads;r record;label text;
begin
 select * into t from public.ed_v1_chat_threads where id=new.thread_id;
 select coalesce(b.label,'General') into label from (select 1) dummy left join public.ed_v1_batches b on b.id=t.batch_id;
 for r in select user_id from public.ed_test_members where role='supervisor' or (role='encoder' and user_id=t.encoder_id) loop
  insert into public.ed_v1_chat_inbox(recipient_id,thread_id,baseline_id,last_message_id,unread_count) values(r.user_id,t.id,new.id-1,new.id,case when r.user_id=new.sender_id then 0 else 1 end)
  on conflict(recipient_id,thread_id) do update set last_message_id=new.id,unread_count=ed_v1_chat_inbox.unread_count+case when r.user_id=new.sender_id then 0 else 1 end;

 end loop;
 return new;
end $$;

create or replace function public.ed_v1_chat_send(p_thread uuid,p_client uuid,p_body text,p_reply bigint default null,p_event uuid default null,p_attachment uuid default null) returns bigint language plpgsql security definer set search_path='' as $$
declare t public.ed_v1_chat_threads;prior public.ed_v1_chat_messages;a public.ed_v1_chat_attachments;result bigint;
begin
 if not public.ed_v1_chat_access(p_thread) then raise exception 'Conversation unavailable' using errcode='42501';end if;
 select * into t from public.ed_v1_chat_threads where id=p_thread;
 if t.batch_id is not null then
  perform 1 from public.ed_v1_batches where id=t.batch_id and deletion_started_at is null for update;
  if not found then raise exception 'Assignment unavailable';end if;
 end if;
 perform 1 from public.ed_test_members where user_id=auth.uid() for update;
 perform 1 from public.ed_v1_chat_threads where id=p_thread for update;
 select * into prior from public.ed_v1_chat_messages where sender_id=auth.uid() and client_id=p_client;
 if found then
  if prior.deleted_at is not null then return prior.id;end if;
  if prior.thread_id<>p_thread or prior.body is distinct from btrim(p_body) or prior.reply_to is distinct from p_reply or prior.event_id is distinct from p_event or prior.attachment_id is distinct from p_attachment then raise exception 'Retry content changed; refresh the conversation before sending';end if;
  return prior.id;
 end if;
 if p_client is null or p_body is null or length(btrim(p_body))>4000 or (p_body !~ '[^[:space:]]' and (p_attachment is null or btrim(p_body)<>'')) then raise exception 'Enter a message of 1–4000 characters or attach a file';end if;
 if p_reply is not null and not exists(select 1 from public.ed_v1_chat_messages where id=p_reply and thread_id=p_thread) then raise exception 'Reply must belong to this conversation';end if;
 if p_event is not null and not exists(select 1 from public.ed_v1_events where id=p_event and batch_id=t.batch_id and status='submitted') then raise exception 'Reference a submitted event in this assignment only';end if;
 if p_attachment is not null then
  select * into a from public.ed_v1_chat_attachments where id=p_attachment and thread_id=p_thread and sender_id=auth.uid();
  if not found or exists(select 1 from public.ed_v1_chat_messages where attachment_id=p_attachment) then raise exception 'Choose an unsent attachment from this conversation';end if;
  if not exists(select 1 from storage.objects o where o.bucket_id='event-desk-chat-files' and o.name=a.path and o.metadata->>'mimetype'=a.mime and (o.metadata->>'size')::bigint=a.bytes) then raise exception 'Finish uploading the attachment before sending';end if;
 end if;
 insert into public.ed_v1_chat_messages(thread_id,sender_id,client_id,body,reply_to,event_id,attachment_id) values(p_thread,auth.uid(),p_client,btrim(p_body),p_reply,p_event,p_attachment) returning ed_v1_chat_messages.id into result;
 return result;
end $$;
revoke all on function public.ed_v1_chat_send(uuid,uuid,text,bigint,uuid,uuid) from public,anon,authenticated;
grant execute on function public.ed_v1_chat_send(uuid,uuid,text,bigint,uuid,uuid) to authenticated;

drop function public.ed_v1_chat_page(uuid,bigint);
create function public.ed_v1_chat_page(p_thread uuid,p_before bigint default null)
returns table(id bigint,sender_id uuid,sender_role text,body text,reply_to bigint,reply_preview text,event_id uuid,event_title text,created_at timestamptz,attachment jsonb,deleted_at timestamptz,mention_ids uuid[],cleanup_pending boolean)
language plpgsql security definer set search_path='' as $$
begin
 if not public.ed_v1_chat_access(p_thread) then raise exception 'Conversation unavailable' using errcode='42501';end if;
 return query select m.id,m.sender_id,coalesce(member.role,'Former member'),m.body,m.reply_to,case when reply.deleted_at is not null then 'Original message deleted' else left(coalesce(nullif(reply.body,''),ra.name),200) end,m.event_id,
 case when e.status='submitted' then e.title else null end,m.created_at,
 case when a.id is null then null else jsonb_build_object('id',a.id,'path',a.path,'name',a.name,'mime',a.mime,'bytes',a.bytes) end,m.deleted_at,case when m.deleted_at is null then array(select recipient_id from public.ed_v1_chat_mentions where message_id=m.id) else array[]::uuid[] end,(m.deleted_at is not null and m.sender_id=auth.uid() and exists(select 1 from public.ed_v1_chat_attachments file join storage.objects o on o.bucket_id='event-desk-chat-files' and o.name=file.path where file.id=m.attachment_id))
 from public.ed_v1_chat_messages m left join public.ed_test_members member on member.user_id=m.sender_id
 left join public.ed_v1_chat_messages reply on reply.id=m.reply_to and reply.thread_id=m.thread_id
 left join public.ed_v1_chat_attachments ra on ra.id=reply.attachment_id
 left join public.ed_v1_chat_attachments a on a.id=m.attachment_id and m.deleted_at is null
 left join public.ed_v1_events e on e.id=m.event_id
 where m.thread_id=p_thread and (p_before is null or m.id<p_before) order by m.id desc limit 50;
end $$;
revoke all on function public.ed_v1_chat_page(uuid,bigint) from public,anon,authenticated;
grant execute on function public.ed_v1_chat_page(uuid,bigint) to authenticated;


create or replace function public.ed_v1_chat_file_access(p_path text,p_action text) returns boolean
language plpgsql stable security definer set search_path='' as $$
declare a public.ed_v1_chat_attachments;linked boolean;
begin
 select * into a from public.ed_v1_chat_attachments where path=p_path;
 if not found then return false;end if;
 select exists(select 1 from public.ed_v1_chat_messages where attachment_id=a.id) into linked;
 if exists(select 1 from public.ed_v1_chat_messages where attachment_id=a.id and deleted_at is not null) then return p_action='delete' and a.sender_id=auth.uid() and public.ed_v1_chat_access(a.thread_id);end if;
 if p_action='delete' and exists(select 1 from public.ed_v1_chat_threads t join public.ed_v1_batches b on b.id=t.batch_id join public.ed_test_members m on m.user_id=auth.uid() where t.id=a.thread_id and m.role='supervisor' and b.deletion_started_at is not null and b.archived_at is not null) then return true;end if;
 if not public.ed_v1_chat_access(a.thread_id) then return false;end if;
 return case p_action when 'read' then linked or a.sender_id=auth.uid() when 'insert' then not linked and a.sender_id=auth.uid() when 'delete' then not linked and a.sender_id=auth.uid() else false end;
end $$;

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
  if linked and not exists(select 1 from public.ed_v1_chat_messages where attachment_id=a.id and deleted_at is not null) and (b.id is null or b.archived_at is null or b.deletion_started_at is null) then raise exception 'A sent attachment cannot be removed';end if;
  return old;
 end if;
 if linked then raise exception 'A sent attachment cannot be overwritten';end if;
 if t.id is null or (t.batch_id is not null and (b.id is null or b.deletion_started_at is not null or b.assigned_to<>t.encoder_id)) then raise exception 'Assignment unavailable';end if;
 if not exists(select 1 from public.ed_test_members where user_id=t.encoder_id and role='encoder') or not exists(select 1 from public.ed_test_members where user_id=a.sender_id and (role='supervisor' or (role='encoder' and user_id=t.encoder_id))) then raise exception 'Attachment unavailable' using errcode='42501';end if;
 return new;
end $$;

create or replace function public.ed_v1_chat_payment_source(p_attachment uuid,p_batch uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare a public.ed_v1_chat_attachments;t public.ed_v1_chat_threads;b public.ed_v1_batches;p public.ed_v1_payments;destination text;copied boolean;
begin
 if not exists(select 1 from public.ed_test_members where user_id=auth.uid() and role='encoder') then raise exception 'Assigned encoder only' using errcode='42501';end if;
 select * into b from public.ed_v1_batches where id=p_batch and assigned_to=auth.uid() and archived_at is null and deletion_started_at is null for update;
 if not found then raise exception 'Choose an active assignment assigned to you' using errcode='42501';end if;
 select * into a from public.ed_v1_chat_attachments where id=p_attachment;
 if not found or not public.ed_v1_chat_access(a.thread_id) then raise exception 'Chat attachment unavailable' using errcode='42501';end if;
 select * into t from public.ed_v1_chat_threads where id=a.thread_id;
 if t.encoder_id<>auth.uid() or (t.batch_id is not null and t.batch_id<>b.id) then raise exception 'Use the payment form for this conversation assignment' using errcode='42501';end if;
 if not exists(select 1 from public.ed_v1_chat_messages where thread_id=t.id and attachment_id=a.id and deleted_at is null) then raise exception 'Send the attachment in chat first';end if;
 if not exists(select 1 from storage.objects o where o.bucket_id='event-desk-chat-files' and o.name=a.path and o.metadata->>'mimetype'=a.mime and (o.metadata->>'size')::bigint=a.bytes) then raise exception 'Chat file is missing or incomplete';end if;
 destination=b.id::text||'/chat-'||a.id::text||case a.mime when 'image/jpeg' then '.jpg' when 'image/png' then '.png' else '.pdf' end;
 select exists(select 1 from storage.objects where bucket_id='event-desk-payment-proofs' and name=destination) into copied;
 if copied and not exists(select 1 from storage.objects o where o.bucket_id='event-desk-payment-proofs' and o.name=destination and o.metadata->>'mimetype'=a.mime and (o.metadata->>'size')::bigint=a.bytes) then raise exception 'Existing proof copy does not match this attachment';end if;
 select * into p from public.ed_v1_payments where batch_id=b.id;
 return jsonb_build_object('attachment_id',a.id,'batch_id',b.id,'batch_label',b.label,'name',a.name,'source_path',a.path,'target_path',destination,'copied',copied,'expected_version',coalesce(p.version,0),'previous_proof',p.proof_path);
end $$;
revoke all on function public.ed_v1_chat_payment_source(uuid,uuid) from public,anon,authenticated;
grant execute on function public.ed_v1_chat_payment_source(uuid,uuid) to authenticated;

create function public.ed_v1_chat_participants(p_thread uuid) returns table(user_id uuid,role text,email text) language plpgsql security definer set search_path='' as $$
begin
 if not public.ed_v1_chat_access(p_thread) then raise exception 'Conversation unavailable' using errcode='42501';end if;
 return query select m.user_id,m.role,u.email::text from public.ed_test_members m join auth.users u on u.id=m.user_id join public.ed_v1_chat_threads t on t.id=p_thread where m.user_id<>auth.uid() and (m.role='supervisor' or (m.role='encoder' and m.user_id=t.encoder_id));
end $$;
create function public.ed_v1_chat_send_mentioned(p_thread uuid,p_client uuid,p_body text,p_reply bigint default null,p_event uuid default null,p_attachment uuid default null,p_mentions uuid[] default '{}') returns bigint language plpgsql security definer set search_path='' as $$
declare result bigint;r uuid;t public.ed_v1_chat_threads;prior bigint;chosen uuid[];
begin
 if not public.ed_v1_chat_access(p_thread) then raise exception 'Conversation unavailable' using errcode='42501';end if;
 select * into t from public.ed_v1_chat_threads where id=p_thread;
 select coalesce(array_agg(distinct x order by x),'{}') into chosen from unnest(p_mentions) x;
 if cardinality(chosen)>20 or exists(select 1 from unnest(chosen) x where x=auth.uid() or not exists(select 1 from public.ed_v1_chat_participants(p_thread) p where p.user_id=x)) then raise exception 'Choose another participant in this conversation';end if;
 result=public.ed_v1_chat_send(p_thread,p_client,p_body,p_reply,p_event,p_attachment);
 if exists(select 1 from public.ed_v1_chat_messages where id=result and deleted_at is not null) then return result;end if;
 -- A retry cannot add recipients to an already saved message.
 if (select mentions_finalized from public.ed_v1_chat_messages where id=result for update) then
  if chosen is distinct from (select coalesce(array_agg(recipient_id order by recipient_id),'{}') from public.ed_v1_chat_mentions where message_id=result) then raise exception 'Retry mentions changed';end if;
  return result;
 end if;
 update public.ed_v1_chat_messages set mentions_finalized=true where id=result;
 foreach r in array chosen loop
  insert into public.ed_v1_chat_mentions values(result,r) on conflict do nothing;
  insert into public.ed_v1_notifications(recipient_id,actor_id,source_key,batch_id,thread_id,chat_message_id,target,kind,message)
  values(r,auth.uid(),'mention:'||result,t.batch_id,t.id,result,'chat','chat_mention','You were mentioned in '||coalesce((select label from public.ed_v1_batches where id=t.batch_id),'General')) on conflict do nothing;
 end loop;
 return result;
end $$;
create function public.ed_v1_chat_delete(p_message bigint) returns text language plpgsql security definer set search_path='' as $$
declare m public.ed_v1_chat_messages;t public.ed_v1_chat_threads;path text;
begin
 select * into m from public.ed_v1_chat_messages where id=p_message;
 if not found or m.sender_id<>auth.uid() or not public.ed_v1_chat_access(m.thread_id) then raise exception 'Only your own messages can be deleted' using errcode='42501';end if;
 select * into t from public.ed_v1_chat_threads where id=m.thread_id;
 if t.batch_id is not null then perform 1 from public.ed_v1_batches where id=t.batch_id for update;end if;
 perform 1 from public.ed_v1_chat_threads where id=t.id for update;
 select * into m from public.ed_v1_chat_messages where id=p_message for update;
 select a.path into path from public.ed_v1_chat_attachments a where a.id=m.attachment_id;
 if m.deleted_at is null then
  update public.ed_v1_chat_messages set body='Message deleted',event_id=null,deleted_at=now(),deleted_by=auth.uid() where id=m.id;
  update public.ed_v1_notifications set message='Mention unavailable: message deleted',read_at=coalesce(read_at,now()),chat_message_id=null where chat_message_id=m.id;
  update public.ed_v1_chat_inbox i set change_version=change_version+1,unread_count=(select count(*) from public.ed_v1_chat_messages x where x.thread_id=t.id and x.id>i.baseline_id and x.sender_id<>i.recipient_id and x.deleted_at is null and not exists(select 1 from public.ed_v1_chat_seen s where s.recipient_id=i.recipient_id and s.message_id=x.id)) where i.thread_id=t.id;
 end if;
 return path;
end $$;
revoke all on function public.ed_v1_chat_participants(uuid),public.ed_v1_chat_send_mentioned(uuid,uuid,text,bigint,uuid,uuid,uuid[]),public.ed_v1_chat_delete(bigint) from public,anon,authenticated;
grant execute on function public.ed_v1_chat_participants(uuid),public.ed_v1_chat_send_mentioned(uuid,uuid,text,bigint,uuid,uuid,uuid[]),public.ed_v1_chat_delete(bigint) to authenticated;
create or replace function public.ed_v1_chat_read(p_thread uuid,p_ids bigint[]) returns void language plpgsql security definer set search_path='' as $$
declare changed integer;
begin
 if not public.ed_v1_chat_access(p_thread) then raise exception 'Conversation unavailable' using errcode='42501';end if;
 if p_ids is null or cardinality(p_ids)>50 then raise exception 'Mark at most 50 loaded messages';end if;
 perform 1 from public.ed_v1_chat_threads where id=p_thread for update;
 perform 1 from public.ed_v1_chat_inbox where recipient_id=auth.uid() and thread_id=p_thread for update;
 insert into public.ed_v1_chat_seen(recipient_id,message_id)
 select auth.uid(),m.id from public.ed_v1_chat_messages m join public.ed_v1_chat_inbox i on i.thread_id=m.thread_id and i.recipient_id=auth.uid()
 where m.thread_id=p_thread and m.deleted_at is null and m.id=any(p_ids) and m.id>i.baseline_id and m.sender_id<>auth.uid() on conflict do nothing;
 get diagnostics changed=row_count;
 update public.ed_v1_chat_inbox set unread_count=greatest(0,unread_count-changed) where recipient_id=auth.uid() and thread_id=p_thread;
 if exists(select 1 from public.ed_v1_chat_inbox where recipient_id=auth.uid() and thread_id=p_thread and unread_count=0) then
  update public.ed_v1_notifications set read_at=now() where recipient_id=auth.uid() and thread_id=p_thread and kind='chat_message' and read_at is null;
 end if;
end $$;

commit;
