begin;
create table public.ed_v1_chat_inbox(recipient_id uuid not null references auth.users(id),thread_id uuid not null references public.ed_v1_chat_threads(id) on delete cascade,baseline_id bigint not null default 0,last_message_id bigint not null,unread_count integer not null default 0 check(unread_count>=0),primary key(recipient_id,thread_id));
create table public.ed_v1_chat_seen(recipient_id uuid not null references auth.users(id),message_id bigint not null references public.ed_v1_chat_messages(id) on delete cascade,primary key(recipient_id,message_id));
alter table public.ed_v1_chat_inbox enable row level security;
alter table public.ed_v1_chat_seen enable row level security;
revoke all on public.ed_v1_chat_inbox,public.ed_v1_chat_seen from public,anon,authenticated;
grant select on public.ed_v1_chat_inbox to authenticated;
grant execute on function public.ed_v1_chat_access(uuid) to authenticated;
create policy own_chat_inbox on public.ed_v1_chat_inbox for select to authenticated using(recipient_id=auth.uid() and public.ed_v1_chat_access(thread_id));
-- Existing history is treated as read at rollout; no retroactive alert storm.
insert into public.ed_v1_chat_inbox(recipient_id,thread_id,baseline_id,last_message_id)
select member.user_id,t.id,max(m.id),max(m.id) from public.ed_v1_chat_threads t join public.ed_v1_chat_messages m on m.thread_id=t.id join public.ed_test_members member on member.role='supervisor' or (member.role='encoder' and member.user_id=t.encoder_id) group by member.user_id,t.id;
alter table public.ed_v1_notifications alter column batch_id drop not null;
alter table public.ed_v1_notifications drop constraint ed_v1_notifications_target_check;
alter table public.ed_v1_notifications add check(target in ('assignment','events','payment','chat'));
alter table public.ed_v1_notifications add column thread_id uuid references public.ed_v1_chat_threads(id) on delete set null;
create unique index ed_one_unread_chat_alert on public.ed_v1_notifications(recipient_id,thread_id) where kind='chat_message' and read_at is null;
create function public.ed_v1_chat_signal() returns trigger language plpgsql security definer set search_path='' as $$
declare t public.ed_v1_chat_threads;r record;label text;
begin
 select * into t from public.ed_v1_chat_threads where id=new.thread_id;
 select coalesce(b.label,'General') into label from (select 1) dummy left join public.ed_v1_batches b on b.id=t.batch_id;
 for r in select user_id from public.ed_test_members where role='supervisor' or (role='encoder' and user_id=t.encoder_id) loop
  insert into public.ed_v1_chat_inbox(recipient_id,thread_id,baseline_id,last_message_id,unread_count) values(r.user_id,t.id,new.id-1,new.id,case when r.user_id=new.sender_id then 0 else 1 end)
  on conflict(recipient_id,thread_id) do update set last_message_id=new.id,unread_count=ed_v1_chat_inbox.unread_count+case when r.user_id=new.sender_id then 0 else 1 end;
  if r.user_id<>new.sender_id then
   insert into public.ed_v1_notifications(recipient_id,actor_id,source_key,batch_id,thread_id,target,kind,message)
   values(r.user_id,new.sender_id,'chat:'||t.id||':'||new.id,t.batch_id,t.id,'chat','chat_message','New messages in '||label)
   on conflict(recipient_id,thread_id) where kind='chat_message' and read_at is null do nothing;
  end if;
 end loop;
 return new;
end $$;
revoke all on function public.ed_v1_chat_signal() from public,anon,authenticated;
create trigger chat_live_signal after insert on public.ed_v1_chat_messages for each row execute function public.ed_v1_chat_signal();
create function public.ed_v1_chat_read(p_thread uuid,p_ids bigint[]) returns void language plpgsql security definer set search_path='' as $$
declare changed integer;
begin
 if not public.ed_v1_chat_access(p_thread) then raise exception 'Conversation unavailable' using errcode='42501';end if;
 if p_ids is null or cardinality(p_ids)>50 then raise exception 'Mark at most 50 loaded messages';end if;
 perform 1 from public.ed_v1_chat_threads where id=p_thread for update;
 perform 1 from public.ed_v1_chat_inbox where recipient_id=auth.uid() and thread_id=p_thread for update;
 insert into public.ed_v1_chat_seen(recipient_id,message_id)
 select auth.uid(),m.id from public.ed_v1_chat_messages m join public.ed_v1_chat_inbox i on i.thread_id=m.thread_id and i.recipient_id=auth.uid()
 where m.thread_id=p_thread and m.id=any(p_ids) and m.id>i.baseline_id and m.sender_id<>auth.uid() on conflict do nothing;
 get diagnostics changed=row_count;
 update public.ed_v1_chat_inbox set unread_count=greatest(0,unread_count-changed) where recipient_id=auth.uid() and thread_id=p_thread;
 if exists(select 1 from public.ed_v1_chat_inbox where recipient_id=auth.uid() and thread_id=p_thread and unread_count=0) then
  update public.ed_v1_notifications set read_at=now() where recipient_id=auth.uid() and thread_id=p_thread and kind='chat_message' and read_at is null;
 end if;
end $$;
revoke all on function public.ed_v1_chat_read(uuid,bigint[]) from public,anon,authenticated;
grant execute on function public.ed_v1_chat_read(uuid,bigint[]) to authenticated;
create function public.ed_v1_chat_destination(p_thread uuid) returns table(batch_id uuid,encoder_id uuid) language plpgsql security definer set search_path='' as $$
begin
 if not public.ed_v1_chat_access(p_thread) then raise exception 'Conversation unavailable' using errcode='42501';end if;
 return query select t.batch_id,t.encoder_id from public.ed_v1_chat_threads t where t.id=p_thread;
end $$;
revoke all on function public.ed_v1_chat_destination(uuid) from public,anon,authenticated;
grant execute on function public.ed_v1_chat_destination(uuid) to authenticated;
-- Publish only recipient-scoped counters/IDs, never message bodies.
do $$begin
 if exists(select 1 from pg_publication where pubname='supabase_realtime') and not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='ed_v1_chat_inbox') then
  execute 'alter publication supabase_realtime add table public.ed_v1_chat_inbox';
 end if;
end $$;
commit;
