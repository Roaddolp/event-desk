begin;
-- Targets intentionally have no batch/event FK: deleted work leaves readable history.
create table public.ed_v1_notifications(
 id uuid primary key default gen_random_uuid(),recipient_id uuid not null references auth.users(id),
 actor_id uuid not null references auth.users(id),source_key text not null,
 batch_id uuid not null,event_id uuid,city text,target text not null check(target in ('assignment','events','payment')),
 event_filter text not null default 'all',kind text not null,message text not null,
 created_at timestamptz not null default now(),read_at timestamptz,
 unique(recipient_id,source_key));
create index ed_notifications_history on public.ed_v1_notifications(recipient_id,created_at desc,id desc);
create index ed_notifications_unread on public.ed_v1_notifications(recipient_id) where read_at is null;
alter table public.ed_v1_notifications enable row level security;
revoke all on public.ed_v1_notifications from public,anon,authenticated;
grant select on public.ed_v1_notifications to authenticated;
create policy own_notifications on public.ed_v1_notifications for select to authenticated using(recipient_id=auth.uid() and exists(select 1 from public.ed_test_members where user_id=auth.uid()));
create function public.ed_v1_read_notifications(p_id uuid default null) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.ed_test_members where user_id=auth.uid()) then raise exception 'Membership required' using errcode='42501';end if;
 update public.ed_v1_notifications set read_at=now() where recipient_id=auth.uid() and read_at is null and (p_id is null or id=p_id);
end $$;
revoke all on function public.ed_v1_read_notifications(uuid) from public,anon,authenticated;
grant execute on function public.ed_v1_read_notifications(uuid) to authenticated;

create function public.ed_v1_notify(p_batch uuid,p_event uuid,p_city text,p_role text,p_target text,p_filter text,p_kind text,p_message text,p_source text)
returns void language plpgsql security definer set search_path='' as $$
begin
 -- No client can invoke this helper; source actions run under their existing checks.
 if not exists(select 1 from public.ed_test_members where user_id=auth.uid()) then return;end if;
 insert into public.ed_v1_notifications(recipient_id,actor_id,source_key,batch_id,event_id,city,target,event_filter,kind,message)
 select m.user_id,auth.uid(),p_source,b.id,p_event,p_city,p_target,p_filter,p_kind,left(case when strpos(p_message,b.label)>0 then p_message else b.label||' · '||p_message end,1000)
 from public.ed_v1_batches b join public.ed_test_members m on m.role=p_role
 where b.id=p_batch and m.user_id<>auth.uid() and (p_role='supervisor' or m.user_id=b.assigned_to)
 on conflict(recipient_id,source_key) do nothing;
end $$;
revoke all on function public.ed_v1_notify(uuid,uuid,text,text,text,text,text,text,text) from public,anon,authenticated;

create function public.ed_v1_notify_batch() returns trigger language plpgsql security definer set search_path='' as $$
declare kind text;msg text;recipient_role text:='encoder';target text:='assignment';flt text:='all';
begin
 if tg_op='INSERT' then kind='assignment_created';msg='New assignment: '||new.label;
 elsif old.submitted_at is null and new.submitted_at is not null then kind='batch_submitted';msg='40 events ready for review: '||new.label;recipient_role='supervisor';target='events';flt='awaiting_review';
 elsif old.archived_at is distinct from new.archived_at then kind=case when new.archived_at is null then 'assignment_restored' else 'assignment_archived' end;msg=case when new.archived_at is null then 'Assignment restored: ' else 'Assignment archived (read-only): ' end||new.label;
 elsif (old.working_start_date,old.working_end_date) is distinct from (new.working_start_date,new.working_end_date) then kind='working_period_updated';msg='Working period updated: '||new.label;
 else return new;end if;
 perform public.ed_v1_notify(new.id,null,null,recipient_role,target,flt,kind,msg,'batch:'||new.id||':'||txid_current());
 return new;
end $$;
create trigger notify_batch after insert or update on public.ed_v1_batches for each row execute function public.ed_v1_notify_batch();

create function public.ed_v1_notify_review() returns trigger language plpgsql security definer set search_path='' as $$
declare e public.ed_v1_events;role_name text;msg text;flt text;
begin
 if new.action not in ('approve','request_changes','resubmit') then return new;end if;
 if new.action='approve' and current_setting('event_desk.bulk_notification',true)='on' then return new;end if;
 select * into e from public.ed_v1_events where id=new.event_id;
 if new.action='request_changes' then role_name='encoder';flt='changes_requested';msg='Changes requested: '||e.title||' — '||left(new.feedback,250);
 elsif new.action='resubmit' then role_name='supervisor';flt='awaiting_review';msg='Correction ready for review: '||e.title;
 else role_name='encoder';flt='approved';msg='Event approved: '||e.title;end if;
 perform public.ed_v1_notify(e.batch_id,e.id,e.city,role_name,'events',flt,new.action,msg,'review:'||new.id);
 return new;
end $$;
create trigger notify_review after insert on public.ed_v1_review_history for each row execute function public.ed_v1_notify_review();

-- Wrap the existing validated city operation: one notification, not one per event.
alter function public.ed_v1_bulk_approve(uuid,text,jsonb) rename to ed_v1_bulk_approve_without_notification;
revoke all on function public.ed_v1_bulk_approve_without_notification(uuid,text,jsonb) from public,anon,authenticated;
create function public.ed_v1_bulk_approve(p_batch uuid,p_city text,p_expected jsonb) returns integer
language plpgsql security definer set search_path='' as $$
declare n integer;prior text;
begin
 prior=current_setting('event_desk.bulk_notification',true);
 perform set_config('event_desk.bulk_notification','on',true);
 n=public.ed_v1_bulk_approve_without_notification(p_batch,p_city,p_expected);
 perform set_config('event_desk.bulk_notification',coalesce(prior,''),true);
 perform public.ed_v1_notify(p_batch,null,p_city,'encoder','events','approved','city_approved',n||' '||p_city||' events approved','city:'||p_batch||':'||p_city||':'||txid_current());
 return n;
end $$;
revoke all on function public.ed_v1_bulk_approve(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.ed_v1_bulk_approve(uuid,text,jsonb) to authenticated;

create function public.ed_v1_notify_payment() returns trigger language plpgsql security definer set search_path='' as $$
declare msg text;kind text;
begin
 if tg_op='UPDATE' and (old.amount,old.currency,old.received_on,old.proof_path,old.paid) is not distinct from (new.amount,new.currency,new.received_on,new.proof_path,new.paid) then return new;end if;
 kind=case when new.paid and (tg_op='INSERT' or not old.paid) then 'payment_received' else 'payment_updated' end;
 select case when kind='payment_received' then 'Encoder marked payment as received: ' else 'Payment record updated: ' end||label into msg from public.ed_v1_batches where id=new.batch_id;
 perform public.ed_v1_notify(new.batch_id,null,null,'supervisor','payment','all',kind,msg,'payment:'||new.batch_id||':'||new.version);
 return new;
end $$;
create trigger notify_payment after insert or update on public.ed_v1_payments for each row execute function public.ed_v1_notify_payment();

create function public.ed_v1_notify_publication() returns trigger language plpgsql security definer set search_path='' as $$
declare e public.ed_v1_events;
begin
 select * into e from public.ed_v1_events where id=new.event_id;
 perform public.ed_v1_notify(e.batch_id,e.id,e.city,'encoder','events','approved','publication_recorded','Facebook publication link recorded: '||e.title,'publication:'||new.id);
 return new;
end $$;
create trigger notify_publication after insert on public.ed_v1_publications for each row execute function public.ed_v1_notify_publication();
revoke all on function public.ed_v1_notify_batch(),public.ed_v1_notify_review(),public.ed_v1_notify_payment(),public.ed_v1_notify_publication() from public,anon,authenticated;
commit;
