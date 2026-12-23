begin;
create table public.ed_v1_chat_attachments(
 id uuid primary key,thread_id uuid not null references public.ed_v1_chat_threads(id) on delete cascade,
 sender_id uuid not null references auth.users(id),name text not null check(length(name) between 1 and 180),
 mime text not null check(mime in ('image/jpeg','image/png','application/pdf')),
 bytes integer not null check(bytes between 1 and 5242880),path text not null unique,created_at timestamptz not null default now());
alter table public.ed_v1_chat_attachments enable row level security;
revoke all on public.ed_v1_chat_attachments from public,anon,authenticated;
alter table public.ed_v1_chat_messages add column attachment_id uuid unique references public.ed_v1_chat_attachments(id);
alter table public.ed_v1_chat_messages drop constraint ed_v1_chat_messages_body_check;
alter table public.ed_v1_chat_messages add check(length(body)<=4000 and (body ~ '[^[:space:]]' or (body='' and attachment_id is not null)));
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('event-desk-chat-files','event-desk-chat-files',false,5242880,array['image/jpeg','image/png','application/pdf']);

create function public.ed_v1_chat_file_access(p_path text,p_action text) returns boolean
language plpgsql stable security definer set search_path='' as $$
declare a public.ed_v1_chat_attachments;linked boolean;
begin
 select * into a from public.ed_v1_chat_attachments where path=p_path;
 if not found then return false;end if;
 select exists(select 1 from public.ed_v1_chat_messages where attachment_id=a.id) into linked;
 if p_action='delete' and exists(select 1 from public.ed_v1_chat_threads t join public.ed_v1_batches b on b.id=t.batch_id join public.ed_test_members m on m.user_id=auth.uid() where t.id=a.thread_id and m.role='supervisor' and b.deletion_started_at is not null and b.archived_at is not null) then return true;end if;
 if not public.ed_v1_chat_access(a.thread_id) then return false;end if;
 return case p_action when 'read' then linked or a.sender_id=auth.uid() when 'insert' then not linked and a.sender_id=auth.uid() when 'delete' then not linked and a.sender_id=auth.uid() else false end;
end $$;
revoke all on function public.ed_v1_chat_file_access(text,text) from public,anon,authenticated;
grant execute on function public.ed_v1_chat_file_access(text,text) to authenticated;
create policy upload_chat_file on storage.objects for insert to authenticated with check(bucket_id='event-desk-chat-files' and public.ed_v1_chat_file_access(name,'insert'));
create policy read_chat_file on storage.objects for select to authenticated using(bucket_id='event-desk-chat-files' and (public.ed_v1_chat_file_access(name,'read') or public.ed_v1_chat_file_access(name,'delete')));
create policy delete_chat_file on storage.objects for delete to authenticated using(bucket_id='event-desk-chat-files' and public.ed_v1_chat_file_access(name,'delete'));

-- Serialize uploads/removals with sending and permanent assignment deletion.
create function public.ed_v1_guard_chat_file() returns trigger language plpgsql security definer set search_path='' as $$
declare a public.ed_v1_chat_attachments;t public.ed_v1_chat_threads;file_path text;
begin
 file_path=case when tg_op='DELETE' then old.name else new.name end;
 select * into a from public.ed_v1_chat_attachments where path=file_path;
 if not found then raise exception 'Reserve this attachment first';end if;
 select * into t from public.ed_v1_chat_threads where id=a.thread_id;
 if t.batch_id is not null then perform 1 from public.ed_v1_batches where id=t.batch_id for update;end if;
 perform 1 from public.ed_v1_chat_threads where id=a.thread_id for update;
 if not public.ed_v1_chat_file_access(file_path,case when tg_op='DELETE' then 'delete' else 'insert' end) then raise exception 'Attachment unavailable' using errcode='42501';end if;
 if tg_op='DELETE' then return old;end if;
 return new;
end $$;
revoke all on function public.ed_v1_guard_chat_file() from public,anon,authenticated;
create trigger guard_chat_upload before insert on storage.objects for each row when(new.bucket_id='event-desk-chat-files') execute function public.ed_v1_guard_chat_file();
create trigger guard_chat_remove before delete on storage.objects for each row when(old.bucket_id='event-desk-chat-files') execute function public.ed_v1_guard_chat_file();

create function public.ed_v1_chat_reserve_file(p_thread uuid,p_id uuid,p_name text,p_mime text,p_bytes integer) returns text
language plpgsql security definer set search_path='' as $$
declare a public.ed_v1_chat_attachments;t public.ed_v1_chat_threads;file_path text;
begin
 if not public.ed_v1_chat_access(p_thread) then raise exception 'Conversation unavailable' using errcode='42501';end if;
 select * into t from public.ed_v1_chat_threads where id=p_thread;
 if t.batch_id is not null then perform 1 from public.ed_v1_batches where id=t.batch_id and deletion_started_at is null for update;if not found then raise exception 'Assignment unavailable';end if;end if;
 perform 1 from public.ed_v1_chat_threads where id=p_thread for update;
 if p_id is null or p_name is null or length(btrim(p_name)) not between 1 and 180 or p_name ~ '[[:cntrl:]/\\]' or p_mime is null or p_mime not in ('image/jpeg','image/png','application/pdf') or p_bytes is null or p_bytes not between 1 and 5242880 then raise exception 'Use a JPG, PNG or PDF up to 5 MB, with a valid file name';end if;
 file_path=p_thread::text||'/'||auth.uid()::text||'/'||p_id::text||case p_mime when 'image/jpeg' then '.jpg' when 'image/png' then '.png' else '.pdf' end;
 insert into public.ed_v1_chat_attachments(id,thread_id,sender_id,name,mime,bytes,path) values(p_id,p_thread,auth.uid(),btrim(p_name),p_mime,p_bytes,file_path) on conflict(id) do nothing;
 select * into a from public.ed_v1_chat_attachments where id=p_id;
 if (a.thread_id,a.sender_id,a.name,a.mime,a.bytes,a.path) is distinct from (p_thread,auth.uid(),btrim(p_name),p_mime,p_bytes,file_path) then raise exception 'Attachment retry changed';end if;
 return file_path;
end $$;
create function public.ed_v1_chat_file_status(p_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare a public.ed_v1_chat_attachments;
begin
 select * into a from public.ed_v1_chat_attachments where id=p_id;
 if not found or a.sender_id<>auth.uid() or not public.ed_v1_chat_access(a.thread_id) then raise exception 'Attachment unavailable' using errcode='42501';end if;
 return jsonb_build_object('uploaded',exists(select 1 from storage.objects where bucket_id='event-desk-chat-files' and name=a.path),'message_id',(select id from public.ed_v1_chat_messages where attachment_id=a.id));
end $$;
create function public.ed_v1_chat_cancel_file(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
declare a public.ed_v1_chat_attachments;t public.ed_v1_chat_threads;
begin
 select * into a from public.ed_v1_chat_attachments where id=p_id;
 if not found then return;end if;
 if a.sender_id<>auth.uid() or not public.ed_v1_chat_access(a.thread_id) then raise exception 'Attachment unavailable' using errcode='42501';end if;
 select * into t from public.ed_v1_chat_threads where id=a.thread_id;
 if t.batch_id is not null then perform 1 from public.ed_v1_batches where id=t.batch_id for update;end if;
 perform 1 from public.ed_v1_chat_threads where id=a.thread_id for update;
 if exists(select 1 from public.ed_v1_chat_messages where attachment_id=a.id) then raise exception 'A sent attachment cannot be removed';end if;
 if exists(select 1 from storage.objects where bucket_id='event-desk-chat-files' and name=a.path) then raise exception 'Remove the uploaded file before cancelling';end if;
 delete from public.ed_v1_chat_attachments where id=a.id;
end $$;
revoke all on function public.ed_v1_chat_reserve_file(uuid,uuid,text,text,integer),public.ed_v1_chat_file_status(uuid),public.ed_v1_chat_cancel_file(uuid) from public,anon,authenticated;
grant execute on function public.ed_v1_chat_reserve_file(uuid,uuid,text,text,integer),public.ed_v1_chat_file_status(uuid),public.ed_v1_chat_cancel_file(uuid) to authenticated;

drop function public.ed_v1_chat_send(uuid,uuid,text,bigint,uuid);
create function public.ed_v1_chat_send(p_thread uuid,p_client uuid,p_body text,p_reply bigint default null,p_event uuid default null,p_attachment uuid default null) returns bigint language plpgsql security definer set search_path='' as $$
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
returns table(id bigint,sender_id uuid,sender_role text,body text,reply_to bigint,reply_preview text,event_id uuid,event_title text,created_at timestamptz,attachment jsonb)
language plpgsql security definer set search_path='' as $$
begin
 if not public.ed_v1_chat_access(p_thread) then raise exception 'Conversation unavailable' using errcode='42501';end if;
 return query select m.id,m.sender_id,coalesce(member.role,'Former member'),m.body,m.reply_to,left(coalesce(nullif(reply.body,''),ra.name),200),m.event_id,
 case when e.status='submitted' then e.title else null end,m.created_at,
 case when a.id is null then null else jsonb_build_object('id',a.id,'path',a.path,'name',a.name,'mime',a.mime,'bytes',a.bytes) end
 from public.ed_v1_chat_messages m left join public.ed_test_members member on member.user_id=m.sender_id
 left join public.ed_v1_chat_messages reply on reply.id=m.reply_to and reply.thread_id=m.thread_id
 left join public.ed_v1_chat_attachments ra on ra.id=reply.attachment_id
 left join public.ed_v1_chat_attachments a on a.id=m.attachment_id
 left join public.ed_v1_events e on e.id=m.event_id
 where m.thread_id=p_thread and (p_before is null or m.id<p_before) order by m.id desc limit 50;
end $$;
revoke all on function public.ed_v1_chat_page(uuid,bigint) from public,anon,authenticated;
grant execute on function public.ed_v1_chat_page(uuid,bigint) to authenticated;

-- Include all assignment chat uploads (even unsent files) in the existing staged deletion.
create or replace function public.ed_v1_delete_assignment(p_batch uuid,p_action text,p_confirmation text default '') returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;files jsonb;messages bigint;
begin
 if not exists(select 1 from public.ed_test_members where user_id=auth.uid() and role='supervisor') then raise exception 'Supervisor only' using errcode='42501';end if;
 perform 1 from public.ed_v1_batches where id=p_batch for update;
 select coalesce(jsonb_agg(o.name),'[]'::jsonb) into files from storage.objects o join public.ed_v1_chat_threads t on t.id::text=split_part(o.name,'/',1) where o.bucket_id='event-desk-chat-files' and t.batch_id=p_batch;
 select count(*) into messages from public.ed_v1_chat_messages m join public.ed_v1_chat_threads t on t.id=m.thread_id where t.batch_id=p_batch;
 if p_action='finish' and jsonb_array_length(files)>0 then raise exception 'Chat attachment cleanup incomplete. Retry permanent deletion.';end if;
 result=public.ed_v1_delete_assignment_without_chat(p_batch,p_action,p_confirmation);
 if p_action in ('preview','start') then result=result||jsonb_build_object('chat_messages',messages,'chat_files',jsonb_array_length(files),'chat_paths',files);end if;
 return result;
end $$;
commit;
