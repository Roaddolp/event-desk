-- Run ONCE after 001-dashboard-drafts.sql in event-desk-dev. No existing drafts deleted.
begin;
alter table public.ed_v1_batches add column submitted_at timestamptz, add column submitted_by uuid references auth.users(id);
create or replace function public.ed_v1_validate_draft() returns trigger language plpgsql security definer set search_path='' as $$
declare b public.ed_v1_batches; n integer;
begin
 select * into b from public.ed_v1_batches where id=new.batch_id for update;
 if not found then raise exception 'Unknown assignment';end if;
 if b.submitted_at is not null then raise exception 'Batch already submitted; drafts are locked';end if;
 if tg_op='UPDATE' and old.status<>'draft' then raise exception 'Submitted events are locked';end if;
 if new.created_by<>b.assigned_to then raise exception 'Event owner must match assignment';end if;
 if (new.start_date is not null and (new.start_date<b.start_date or new.start_date>b.end_date)) or (new.end_date is not null and (new.end_date<b.start_date or new.end_date>b.end_date)) then raise exception 'Event dates must be within assignment';end if;
 select count(*) into n from public.ed_v1_events where batch_id=new.batch_id and city=new.city and id<>new.id;
 if n>=5 then raise exception 'City already has five events';end if;
 if tg_op='UPDATE' then new.version=old.version+1;else new.version=1;end if;
 new.updated_at=now();return new;
end $$;
revoke all on function public.ed_v1_validate_draft() from public,anon,authenticated;
create function public.ed_v1_submit_batch(p_batch_id uuid,p_expected jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare b public.ed_v1_batches; stamp timestamptz:=now(); total integer;
begin
 if auth.uid() is null or not exists(select 1 from public.ed_test_members where user_id=auth.uid() and role='encoder') then raise exception 'Only the assigned encoder may submit' using errcode='42501';end if;
 select * into b from public.ed_v1_batches where id=p_batch_id for update;
 if not found or b.assigned_to<>auth.uid() then raise exception 'Only the assigned encoder may submit' using errcode='42501';end if;
 if b.submitted_at is not null then raise exception 'Batch already submitted';end if;
 -- Same batch lock as inserts/edits. Lock current rows before validation and atomic update.
 perform id from public.ed_v1_events where batch_id=p_batch_id order by id for update;
 select count(*) into total from public.ed_v1_events where batch_id=p_batch_id;
 if total<>40 or exists(select 1 from (values('Melbourne'),('Perth'),('Houston'),('London'),('Brisbane'),('Sydney'),('Phoenix'),('Adelaide')) c(city) where (select count(*) from public.ed_v1_events e where e.batch_id=p_batch_id and e.city=c.city)<>5) then raise exception 'Batch requires five events per city, forty total';end if;
 if jsonb_typeof(p_expected) is distinct from 'array' then raise exception 'Refresh and review the current batch before submitting';end if;
 if jsonb_array_length(p_expected)<>40 or (select count(distinct x->>'id') from jsonb_array_elements(p_expected) x)<>40 then raise exception 'Refresh and review the current batch before submitting';end if;
 if exists(select 1 from public.ed_v1_events e where e.batch_id=p_batch_id and not exists(select 1 from jsonb_array_elements(p_expected) x where x->>'id'=e.id::text and x->>'version'=e.version::text)) then raise exception 'Batch changed since preview; refresh and review it again';end if;
 if exists(select 1 from public.ed_v1_events e where e.batch_id=p_batch_id and (
  e.status<>'draft' or e.created_by<>b.assigned_to or
  e.title !~ '[^[:space:]]' or e.description !~ '[^[:space:]]' or e.venue !~ '[^[:space:]]' or
  e.source_url !~ '^https?://[^/@[:space:]]+([/?#][^[:space:]]*)?$' or
  e.start_date is null or e.end_date is null or e.start_date<b.start_date or e.end_date>b.end_date or e.end_date<e.start_date or
  cardinality(e.categories)=0 or cardinality(e.categories)<>(select count(distinct cat) from unnest(e.categories) cat)
 )) then raise exception 'Complete every event: title, source, description, venue, dates and categories';end if;
 update public.ed_v1_events set status='submitted' where batch_id=p_batch_id;
 update public.ed_v1_batches set submitted_at=stamp,submitted_by=auth.uid() where id=p_batch_id;
 return jsonb_build_object('batch_id',p_batch_id,'submitted_at',stamp,'submitted_by',auth.uid(),'event_count',total);
end $$;
revoke all on function public.ed_v1_submit_batch(uuid,jsonb) from public,anon,authenticated;
grant execute on function public.ed_v1_submit_batch(uuid,jsonb) to authenticated;
commit;
-- No direct event status/batch update grant. Submission uses this validated atomic function only.
