begin;
create or replace function public.ed_v1_notify_batch() returns trigger language plpgsql security definer set search_path='' as $$
declare kind text;msg text;recipient_role text:='encoder';target text:='assignment';flt text:='all';
begin
 if tg_op='INSERT' then kind='assignment_created';msg='New assignment: '||new.label;
 elsif old.submitted_at is null and new.submitted_at is not null then
  kind='batch_submitted';msg='Batch submitted and ready for review: '||new.label||case when exists(select 1 from public.ed_v1_payments where batch_id=new.id and paid) then '. Payment already recorded.' else '. Awaiting payment; payment may now be arranged.' end;recipient_role='supervisor';target='events';flt='awaiting_review';
 elsif old.archived_at is distinct from new.archived_at then return new;
 elsif (old.working_start_date,old.working_end_date) is distinct from (new.working_start_date,new.working_end_date) then kind='working_period_updated';msg='Working period updated: '||new.label;
 else return new;end if;
 perform public.ed_v1_notify(new.id,null,null,recipient_role,target,flt,kind,msg,'batch:'||new.id||':'||txid_current());return new;
end $$;

create table public.ed_v1_email_test_config(singleton boolean primary key default true check(singleton),allowed text[] not null);
insert into public.ed_v1_email_test_config values(true,array[]::text[]);
alter table public.ed_v1_email_test_config enable row level security;
revoke all on public.ed_v1_email_test_config from public,anon,authenticated;
create table public.ed_v1_payment_followups(
 id uuid primary key,batch_id uuid not null references public.ed_v1_batches(id) on delete cascade,
 actor_id uuid not null references auth.users(id),recipients text[] not null,subject text not null,body text not null,snapshot jsonb not null,
 status text not null default 'prepared' check(status in ('prepared','sending','sent','failed','uncertain','cancelled')),
 created_at timestamptz not null default now(),attempted_at timestamptz,sent_at timestamptz,error_code text);
create index ed_followup_batch_history on public.ed_v1_payment_followups(batch_id,created_at desc);
alter table public.ed_v1_payment_followups enable row level security;
revoke all on public.ed_v1_payment_followups from public,anon,authenticated;
grant select on public.ed_v1_payment_followups to authenticated;
create policy followup_history on public.ed_v1_payment_followups for select to authenticated using(exists(select 1 from public.ed_v1_batches where id=batch_id));

create function public.ed_v1_followup_configure(p_allowed text[]) returns void language plpgsql security definer set search_path='' as $$
begin
 if p_allowed is null or cardinality(p_allowed) not between 1 and 10 or exists(select 1 from unnest(p_allowed) e where e is null or e !~ '^[a-z0-9.!#$%&''*+/=?^_`{|}~-]+@[a-z0-9.-]+\.[a-z]{2,}$') then raise exception 'Invalid dummy email allowlist';end if;
 update public.ed_v1_email_test_config set allowed=p_allowed where singleton;
end $$;
create function public.ed_v1_followup_snapshot(p_batch uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('label',b.label,'submitted',b.submitted_at,'working_start',b.working_start_date,'working_end',b.working_end_date,'coverage_start',b.start_date,'coverage_end',b.end_date,'payment_version',coalesce(p.version,0)) from public.ed_v1_batches b left join public.ed_v1_payments p on p.batch_id=b.id where b.id=p_batch
$$;
create function public.ed_v1_followup_prepare(p_batch uuid,p_request uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare b public.ed_v1_batches;prior public.ed_v1_payment_followups;recipients text[];allowlist text[];title text;content text;
begin
 select * into b from public.ed_v1_batches where id=p_batch and assigned_to=auth.uid() and archived_at is null and deletion_started_at is null and submitted_at is not null for update;
 if not found or not exists(select 1 from public.ed_test_members where user_id=auth.uid() and role='encoder') then raise exception 'Only the assigned encoder can follow up on an active submitted batch' using errcode='42501';end if;
 if exists(select 1 from public.ed_v1_payments where batch_id=b.id and paid) then raise exception 'Payment is already marked paid';end if;
 select allowed into allowlist from public.ed_v1_email_test_config where singleton;
 if not exists(select 1 from auth.users where id=auth.uid() and lower(email)=any(allowlist)) then raise exception 'Dummy accounts only: this encoder is not allowlisted' using errcode='42501';end if;
 select array_agg(lower(u.email) order by lower(u.email)) into recipients from auth.users u join public.ed_test_members m on m.user_id=u.id where m.role='supervisor' and lower(u.email)=any(allowlist);
 if coalesce(cardinality(recipients),0)=0 then raise exception 'No allowlisted dummy supervisor email is configured';end if;
 select * into prior from public.ed_v1_payment_followups where id=p_request;
 if found then
  if prior.actor_id<>auth.uid() or prior.batch_id<>b.id then raise exception 'Follow-up unavailable' using errcode='42501';end if;
  return to_jsonb(prior);
 end if;
 if p_request is null then raise exception 'A request ID is required';end if;
 if exists(select 1 from public.ed_v1_payment_followups where batch_id=b.id and status in ('sending','sent','uncertain') and attempted_at>now()-interval '24 hours') then raise exception 'A payment follow-up was already attempted within the last 24 hours. Check its history.';end if;
 title='[DUMMY TEST] Payment follow-up: '||regexp_replace(b.label,E'[\r\n]',' ','g');
 content='Hello,'||E'\n\n'||'This is a payment follow-up for the submitted batch: '||b.label||E'\n'||'Working period: '||coalesce(b.working_start_date::text||' to '||b.working_end_date::text,'Not scheduled')||E'\n'||'Event coverage: '||b.start_date::text||' to '||b.end_date::text||E'\n'||'Submitted: '||to_char(b.submitted_at at time zone 'Asia/Manila','DD Mon YYYY HH24:MI')||' PHT'||E'\n\n'||'Payment has not been recorded as received. Please check and arrange payment when possible.'||E'\n\n'||'View payment: https://event-desk-appv1.pages.dev/?payment_batch='||b.id||E'\n\n'||'Thank you.'||E'\n\n'||'Event Desk dummy-account test. Sent manually by the assigned encoder.';
 insert into public.ed_v1_payment_followups(id,batch_id,actor_id,recipients,subject,body,snapshot) values(p_request,b.id,auth.uid(),recipients,title,content,public.ed_v1_followup_snapshot(b.id)) returning * into prior;
 return to_jsonb(prior);
end $$;
create function public.ed_v1_followup_cancel(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 update public.ed_v1_payment_followups set status='cancelled' where id=p_id and actor_id=auth.uid() and status='prepared';
end $$;
create function public.ed_v1_followup_claim(p_id uuid,p_actor uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare f public.ed_v1_payment_followups;b public.ed_v1_batches;allowlist text[];
begin
 select * into f from public.ed_v1_payment_followups where id=p_id;
 if not found or f.actor_id<>p_actor then raise exception 'Follow-up unavailable';end if;
 select * into b from public.ed_v1_batches where id=f.batch_id for update;
 select * into f from public.ed_v1_payment_followups where id=p_id for update;
 if f.status<>'prepared' then return jsonb_build_object('dispatch',false,'status',f.status,'id',f.id);end if;
 if b.id is null or b.assigned_to<>p_actor or b.archived_at is not null or b.deletion_started_at is not null or b.submitted_at is null or not exists(select 1 from public.ed_test_members where user_id=p_actor and role='encoder') then raise exception 'Assignment is no longer eligible';end if;
 if exists(select 1 from public.ed_v1_payments where batch_id=b.id and paid) then raise exception 'Payment is already marked paid';end if;
 if f.created_at<now()-interval '15 minutes' or f.snapshot is distinct from public.ed_v1_followup_snapshot(b.id) then raise exception 'The preview expired or the batch/payment changed. Preview again.';end if;
 select allowed into allowlist from public.ed_v1_email_test_config where singleton;
 if not exists(select 1 from auth.users where id=p_actor and lower(email)=any(allowlist)) or exists(select 1 from unnest(f.recipients) e where not(e=any(allowlist)) or not exists(select 1 from auth.users u join public.ed_test_members m on m.user_id=u.id where lower(u.email)=e and m.role='supervisor')) then raise exception 'Dummy recipient settings changed. Preview again.';end if;
 if exists(select 1 from public.ed_v1_payment_followups where batch_id=b.id and id<>f.id and status in ('sending','sent','uncertain') and attempted_at>now()-interval '24 hours') then raise exception 'Another follow-up was attempted within the last 24 hours';end if;
 update public.ed_v1_payment_followups set status='sending',attempted_at=now() where id=f.id;
 return jsonb_build_object('dispatch',true,'status','sending','id',f.id,'recipients',f.recipients,'subject',f.subject,'body',f.body);
end $$;
create function public.ed_v1_followup_ready(p_id uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.ed_v1_payment_followups f join public.ed_v1_batches b on b.id=f.batch_id join public.ed_test_members m on m.user_id=f.actor_id join auth.users u on u.id=f.actor_id cross join public.ed_v1_email_test_config c
 where f.id=p_id and f.status='sending' and b.assigned_to=f.actor_id and m.role='encoder' and b.archived_at is null and b.deletion_started_at is null and b.submitted_at is not null and not exists(select 1 from public.ed_v1_payments p where p.batch_id=b.id and p.paid) and f.snapshot=public.ed_v1_followup_snapshot(b.id) and lower(u.email)=any(c.allowed) and not exists(select 1 from unnest(f.recipients) e where not(e=any(c.allowed)) or not exists(select 1 from auth.users recipient join public.ed_test_members supervisor on supervisor.user_id=recipient.id where lower(recipient.email)=e and supervisor.role='supervisor')))
$$;
create function public.ed_v1_followup_finish(p_id uuid,p_status text,p_code text default null) returns void language plpgsql security definer set search_path='' as $$
begin
 if p_status not in ('sent','failed','uncertain','cancelled') or (p_code is not null and p_code not in ('smtp_connection','smtp_auth','smtp_rejected','delivery_uncertain','partial_acceptance','batch_changed')) then raise exception 'Invalid delivery outcome';end if;
 update public.ed_v1_payment_followups set status=p_status,error_code=p_code,sent_at=case when p_status='sent' then now() else null end where id=p_id and status='sending';
end $$;
revoke all on function public.ed_v1_followup_configure(text[]),public.ed_v1_followup_snapshot(uuid),public.ed_v1_followup_prepare(uuid,uuid),public.ed_v1_followup_cancel(uuid),public.ed_v1_followup_claim(uuid,uuid),public.ed_v1_followup_ready(uuid),public.ed_v1_followup_finish(uuid,text,text) from public,anon,authenticated;
grant execute on function public.ed_v1_followup_prepare(uuid,uuid),public.ed_v1_followup_cancel(uuid) to authenticated;
grant execute on function public.ed_v1_followup_configure(text[]),public.ed_v1_followup_claim(uuid,uuid),public.ed_v1_followup_ready(uuid),public.ed_v1_followup_finish(uuid,text,text) to service_role;
alter function public.ed_v1_delete_assignment(uuid,text,text) rename to ed_v1_delete_assignment_without_followups;
revoke all on function public.ed_v1_delete_assignment_without_followups(uuid,text,text) from public,anon,authenticated;
create function public.ed_v1_delete_assignment(p_batch uuid,p_action text,p_confirmation text default '') returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 result=public.ed_v1_delete_assignment_without_followups(p_batch,p_action,p_confirmation);
 if p_action in ('preview','start') then result=result||jsonb_build_object('payment_followups',(select count(*) from public.ed_v1_payment_followups where batch_id=p_batch));end if;
 return result;
end $$;
revoke all on function public.ed_v1_delete_assignment(uuid,text,text) from public,anon,authenticated;
grant execute on function public.ed_v1_delete_assignment(uuid,text,text) to authenticated;
commit;
