begin;
create table public.ed_v1_chat_threads(id uuid primary key default gen_random_uuid(),encoder_id uuid not null references auth.users(id),batch_id uuid unique references public.ed_v1_batches(id) on delete cascade,created_at timestamptz not null default now());
create unique index ed_chat_general on public.ed_v1_chat_threads(encoder_id) where batch_id is null;
create table public.ed_v1_chat_messages(id bigint generated always as identity primary key,thread_id uuid not null references public.ed_v1_chat_threads(id) on delete cascade,sender_id uuid not null references auth.users(id),client_id uuid not null,body text not null check(length(body) between 1 and 4000 and body ~ '[^[:space:]]'),reply_to bigint references public.ed_v1_chat_messages(id) on delete set null,event_id uuid references public.ed_v1_events(id) on delete set null,created_at timestamptz not null default now(),unique(sender_id,client_id));
create index ed_chat_message_page on public.ed_v1_chat_messages(thread_id,id desc);
alter table public.ed_v1_chat_threads enable row level security;
alter table public.ed_v1_chat_messages enable row level security;
revoke all on public.ed_v1_chat_threads,public.ed_v1_chat_messages from public,anon,authenticated;
-- Only RPCs expose messages: no direct writes, edits or deletes from clients.
create function public.ed_v1_chat_access(p_thread uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.ed_v1_chat_threads t join public.ed_test_members m on m.user_id=auth.uid()
 where t.id=p_thread and (m.role='supervisor' or (m.role='encoder' and t.encoder_id=m.user_id))
 and exists(select 1 from public.ed_test_members owner where owner.user_id=t.encoder_id and owner.role='encoder')
 and (t.batch_id is null or exists(select 1 from public.ed_v1_batches b where b.id=t.batch_id and b.assigned_to=t.encoder_id and b.deletion_started_at is null)))
$$;
revoke all on function public.ed_v1_chat_access(uuid) from public,anon,authenticated;
create function public.ed_v1_chat_thread(p_encoder uuid default null,p_batch uuid default null) returns uuid language plpgsql security definer set search_path='' as $$
declare encoder uuid;result uuid;member_role text;
begin
 select role into member_role from public.ed_test_members where user_id=auth.uid();
 if member_role is null then raise exception 'Membership required' using errcode='42501';end if;
 if p_batch is not null then
  select assigned_to into encoder from public.ed_v1_batches where id=p_batch and deletion_started_at is null for update;
  if not found then raise exception 'Assignment unavailable';end if;
 else encoder=coalesce(p_encoder,auth.uid());end if;
 if member_role<>'supervisor' and encoder<>auth.uid() then raise exception 'Conversation unavailable' using errcode='42501';end if;
 perform 1 from public.ed_test_members where user_id=encoder and role='encoder' for update;
 if not found then raise exception 'Choose an authorized encoder';end if;
 if p_batch is null then
  insert into public.ed_v1_chat_threads(encoder_id) values(encoder) on conflict(encoder_id) where batch_id is null do nothing;
  select id into result from public.ed_v1_chat_threads where encoder_id=encoder and batch_id is null;
 else
  insert into public.ed_v1_chat_threads(encoder_id,batch_id) values(encoder,p_batch) on conflict(batch_id) do nothing;
  select id into result from public.ed_v1_chat_threads where batch_id=p_batch;
 end if;
 if not public.ed_v1_chat_access(result) then raise exception 'Conversation unavailable' using errcode='42501';end if;
 return result;
end $$;
create function public.ed_v1_chat_page(p_thread uuid,p_before bigint default null)
returns table(id bigint,sender_id uuid,sender_role text,body text,reply_to bigint,reply_preview text,event_id uuid,event_title text,created_at timestamptz)
language plpgsql security definer set search_path='' as $$
begin
 if not public.ed_v1_chat_access(p_thread) then raise exception 'Conversation unavailable' using errcode='42501';end if;
 return query select m.id,m.sender_id,coalesce(member.role,'Former member'),m.body,m.reply_to,left(reply.body,200),m.event_id,
 case when e.status='submitted' then e.title else null end,m.created_at
 from public.ed_v1_chat_messages m left join public.ed_test_members member on member.user_id=m.sender_id
 left join public.ed_v1_chat_messages reply on reply.id=m.reply_to and reply.thread_id=m.thread_id
 left join public.ed_v1_events e on e.id=m.event_id
 where m.thread_id=p_thread and (p_before is null or m.id<p_before) order by m.id desc limit 50;
end $$;
create function public.ed_v1_chat_send(p_thread uuid,p_client uuid,p_body text,p_reply bigint default null,p_event uuid default null) returns bigint language plpgsql security definer set search_path='' as $$
declare t public.ed_v1_chat_threads;prior public.ed_v1_chat_messages;result bigint;
begin
 if not public.ed_v1_chat_access(p_thread) then raise exception 'Conversation unavailable' using errcode='42501';end if;
 select * into t from public.ed_v1_chat_threads where id=p_thread;
 if t.batch_id is not null then
  perform 1 from public.ed_v1_batches where id=t.batch_id and deletion_started_at is null for update;
  if not found then raise exception 'Assignment unavailable';end if;
 end if;
 -- Keep lock order consistent with conversation creation and batch deletion.
 -- Serialize a sender's retries across all threads before checking the unique key.
 perform 1 from public.ed_test_members where user_id=auth.uid() for update;
 perform 1 from public.ed_v1_chat_threads where id=p_thread for update;
 select * into prior from public.ed_v1_chat_messages where sender_id=auth.uid() and client_id=p_client;
 if found then
  if prior.thread_id<>p_thread or prior.body is distinct from btrim(p_body) or prior.reply_to is distinct from p_reply or prior.event_id is distinct from p_event then raise exception 'Retry content changed; refresh the conversation before sending';end if;
  return prior.id;
 end if;
 if p_client is null or p_body is null or length(btrim(p_body)) not between 1 and 4000 or p_body !~ '[^[:space:]]' then raise exception 'Enter a message of 1–4000 characters';end if;
 if p_reply is not null and not exists(select 1 from public.ed_v1_chat_messages where id=p_reply and thread_id=p_thread) then raise exception 'Reply must belong to this conversation';end if;
 if p_event is not null and not exists(select 1 from public.ed_v1_events where id=p_event and batch_id=t.batch_id and status='submitted') then raise exception 'Reference a submitted event in this assignment only';end if;
 insert into public.ed_v1_chat_messages(thread_id,sender_id,client_id,body,reply_to,event_id) values(p_thread,auth.uid(),p_client,btrim(p_body),p_reply,p_event) returning ed_v1_chat_messages.id into result;
 return result;
end $$;
revoke all on function public.ed_v1_chat_thread(uuid,uuid),public.ed_v1_chat_page(uuid,bigint),public.ed_v1_chat_send(uuid,uuid,text,bigint,uuid) from public,anon,authenticated;
grant execute on function public.ed_v1_chat_thread(uuid,uuid),public.ed_v1_chat_page(uuid,bigint),public.ed_v1_chat_send(uuid,uuid,text,bigint,uuid) to authenticated;
-- Keep the existing delete validation and proof cleanup; add chat impact counts.
alter function public.ed_v1_delete_assignment(uuid,text,text) rename to ed_v1_delete_assignment_without_chat;
revoke all on function public.ed_v1_delete_assignment_without_chat(uuid,text,text) from public,anon,authenticated;
create function public.ed_v1_delete_assignment(p_batch uuid,p_action text,p_confirmation text default '') returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 result=public.ed_v1_delete_assignment_without_chat(p_batch,p_action,p_confirmation);
 if p_action in ('preview','start') then
  result=result||jsonb_build_object('chat_messages',(select count(*) from public.ed_v1_chat_messages m join public.ed_v1_chat_threads t on t.id=m.thread_id where t.batch_id=p_batch));
 end if;
 return result;
end $$;
revoke all on function public.ed_v1_delete_assignment(uuid,text,text) from public,anon,authenticated;
grant execute on function public.ed_v1_delete_assignment(uuid,text,text) to authenticated;
commit;
