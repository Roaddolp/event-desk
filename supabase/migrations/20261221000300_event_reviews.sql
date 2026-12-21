begin;
alter table public.ed_v1_events add column review_state text not null default 'pending' check(review_state in ('pending','changes_requested','approved'));
create table public.ed_v1_corrections(event_id uuid primary key references public.ed_v1_events(id),owner_id uuid not null references auth.users(id),details jsonb not null);
create table public.ed_v1_review_history(id uuid primary key default gen_random_uuid(),event_id uuid not null references public.ed_v1_events(id),actor_id uuid not null references auth.users(id),action text not null,feedback text not null default '',snapshot jsonb not null,created_at timestamptz not null default now());
alter table public.ed_v1_corrections enable row level security;
alter table public.ed_v1_review_history enable row level security;
revoke all on public.ed_v1_corrections,public.ed_v1_review_history from public,anon,authenticated;
grant select on public.ed_v1_corrections,public.ed_v1_review_history to authenticated;
create policy own_correction on public.ed_v1_corrections for select to authenticated using(owner_id=auth.uid() and exists(select 1 from public.ed_test_members where user_id=auth.uid() and role='encoder'));
create policy visible_history on public.ed_v1_review_history for select to authenticated using(exists(select 1 from public.ed_v1_events e where e.id=event_id and e.status='submitted'));
-- Existing draft RLS still prohibits all direct updates to submitted records.
create or replace function public.ed_v1_validate_draft() returns trigger language plpgsql security definer set search_path='' as $$
declare b public.ed_v1_batches;n integer;
begin
 select * into b from public.ed_v1_batches where id=new.batch_id for update;
 if not found then raise exception 'Unknown assignment';end if;
 if b.submitted_at is not null and (tg_op<>'UPDATE' or old.status<>'submitted' or new.status<>'submitted') then raise exception 'Batch already submitted; drafts are locked';end if;
 if new.created_by<>b.assigned_to then raise exception 'Event owner must match assignment';end if;
 if (new.start_date is not null and (new.start_date<b.start_date or new.start_date>b.end_date)) or (new.end_date is not null and (new.end_date<b.start_date or new.end_date>b.end_date)) then raise exception 'Event dates must be within assignment';end if;
 select count(*) into n from public.ed_v1_events where batch_id=new.batch_id and city=new.city and id<>new.id;
 if n>=5 then raise exception 'City already has five events';end if;
 if tg_op='UPDATE' then new.version=old.version+1;else new.version=1;end if;
 new.updated_at=now();return new;
end $$;
create function public.ed_v1_review_event(p_id uuid,p_expected integer,p_action text,p_feedback text default '',p_details jsonb default null) returns void language plpgsql security definer set search_path='' as $$
declare e public.ed_v1_events;d public.ed_v1_events;r text;payload jsonb;
begin
 select role into r from public.ed_test_members where user_id=auth.uid();
 select * into e from public.ed_v1_events where id=p_id for update;
 if not found or e.status<>'submitted' or r is null then raise exception 'Submitted record unavailable' using errcode='42501';end if;
 if e.version<>p_expected then raise exception 'Record changed; refresh and reopen before retrying';end if;
 if p_action in ('approve','request_changes') then
  if r<>'supervisor' then raise exception 'Supervisor only' using errcode='42501';end if;
  if e.review_state<>'pending' then raise exception 'Event is not awaiting review';end if;
  if p_action='request_changes' and coalesce(p_feedback,'') !~ '[^[:space:]]' then raise exception 'Explain the requested changes';end if;
  if length(coalesce(p_feedback,''))>5000 then raise exception 'Feedback exceeds 5000 characters';end if;
  update public.ed_v1_events set review_state=case when p_action='approve' then 'approved' else 'changes_requested' end where id=p_id;
 elsif p_action in ('save_correction','resubmit') then
  if r<>'encoder' or e.created_by<>auth.uid() then raise exception 'Assigned encoder only' using errcode='42501';end if;
  if e.review_state<>'changes_requested' then raise exception 'Only returned events may be corrected';end if;
  if jsonb_typeof(p_details) is distinct from 'object' then raise exception 'Correction details required';end if;
  payload=jsonb_build_object('title',p_details->'title','source_url',p_details->'source_url','description',p_details->'description','venue',p_details->'venue','start_date',p_details->'start_date','end_date',p_details->'end_date','categories',p_details->'categories');
  d=jsonb_populate_record(e,payload);
  if d.title is null or length(d.title)>200 or d.source_url is null or d.source_url !~ '^https?://[^/@[:space:]]+([/?#][^[:space:]]*)?$' then raise exception 'Valid title and source required';end if;
  if p_action='save_correction' then
   insert into public.ed_v1_corrections values(p_id,auth.uid(),payload) on conflict(event_id) do update set details=excluded.details;
   update public.ed_v1_events set review_state=review_state where id=p_id;
   return;
  end if;
  if coalesce(d.title,'') !~ '[^[:space:]]' or coalesce(d.description,'') !~ '[^[:space:]]' or coalesce(d.venue,'') !~ '[^[:space:]]' or d.start_date is null or d.end_date is null or coalesce(cardinality(d.categories),0)=0 or cardinality(d.categories)<>(select count(distinct c) from unnest(d.categories)c) then raise exception 'Complete all required correction details';end if;
  update public.ed_v1_events set title=d.title,source_url=d.source_url,description=d.description,venue=d.venue,start_date=d.start_date,end_date=d.end_date,categories=d.categories,review_state='pending' where id=p_id;
  delete from public.ed_v1_corrections where event_id=p_id;
 else raise exception 'Unknown review action';end if;
 insert into public.ed_v1_review_history(event_id,actor_id,action,feedback,snapshot) values(p_id,auth.uid(),p_action,coalesce(p_feedback,''),to_jsonb(e));
end $$;
revoke all on function public.ed_v1_review_event(uuid,integer,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.ed_v1_review_event(uuid,integer,text,text,jsonb) to authenticated;
commit;
