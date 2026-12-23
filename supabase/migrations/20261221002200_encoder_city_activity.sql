begin;
create table public.ed_v1_private_activity(id uuid primary key default gen_random_uuid(),event_id uuid not null references public.ed_v1_events(id) on delete cascade,owner_id uuid not null references auth.users(id),kind text not null,title text not null,created_at timestamptz not null default now());
alter table public.ed_v1_private_activity enable row level security;
revoke all on public.ed_v1_private_activity from public,anon,authenticated;
grant select on public.ed_v1_private_activity to authenticated;
create policy own_private_activity on public.ed_v1_private_activity for select to authenticated using(owner_id=auth.uid() and exists(select 1 from public.ed_test_members where user_id=auth.uid() and role='encoder'));
create function public.ed_v1_log_private_activity() returns trigger language plpgsql security definer set search_path='' as $$
declare e public.ed_v1_events;
begin
 if tg_table_name='ed_v1_events' then
  if new.status<>'draft' then return new;end if;
  if tg_op='UPDATE' and (old.title,old.source_url,old.city,old.description,old.venue,old.start_date,old.end_date,old.categories) is not distinct from (new.title,new.source_url,new.city,new.description,new.venue,new.start_date,new.end_date,new.categories) then return new;end if;
  e=new;
 else
  if tg_op='UPDATE' and old.details is not distinct from new.details then return new;end if;
  select * into e from public.ed_v1_events where id=new.event_id;
 end if;
 if e.created_by=auth.uid() and exists(select 1 from public.ed_test_members where user_id=auth.uid() and role='encoder') then
  insert into public.ed_v1_private_activity(event_id,owner_id,kind,title) values(e.id,e.created_by,case when tg_table_name='ed_v1_events' then 'draft_saved' else 'correction_saved' end,e.title);
 end if;
 return new;
end $$;
revoke all on function public.ed_v1_log_private_activity() from public,anon,authenticated;
create trigger private_draft_activity after insert or update on public.ed_v1_events for each row execute function public.ed_v1_log_private_activity();
create trigger private_correction_activity after insert or update on public.ed_v1_corrections for each row execute function public.ed_v1_log_private_activity();
create function public.ed_v1_encoder_city_activity(p_batch uuid)
returns table(city text,kind text,title text,event_count integer,occurred_at timestamptz,activity_id text,feedback text)
language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.ed_v1_batches b join public.ed_test_members m on m.user_id=b.assigned_to where b.id=p_batch and b.assigned_to=auth.uid() and m.role='encoder') then raise exception 'Assigned encoder only' using errcode='42501';end if;
 return query
 with reviews as (
  select e.city,h.action,coalesce(h.snapshot->>'title',e.title) as title,h.id,h.actor_id,h.created_at,h.feedback,
   h.action='approve' and h.feedback in ('Approved through city review','Approved through batch review') as bulk
  from public.ed_v1_events e join public.ed_v1_review_history h on h.event_id=e.id
  where e.batch_id=p_batch and h.action in ('approve','request_changes','resubmit')
 ), activities as (
  select r.city,r.action as kind,r.title,1 as event_count,r.created_at as occurred_at,'review:'||r.id as activity_id from reviews r where not r.bulk
  union all
  select r.city,'city_approved',null::text,count(*)::integer,r.created_at,'bulk:'||r.city||':'||r.actor_id||':'||r.created_at from reviews r where r.bulk group by r.city,r.actor_id,r.created_at
  union all
  select e.city,a.kind,a.title,1,a.created_at,'private:'||a.id from public.ed_v1_private_activity a join public.ed_v1_events e on e.id=a.event_id where e.batch_id=p_batch and a.owner_id=auth.uid()
  union all
  select c.city,'batch_submitted',null::text,5,b.submitted_at,'submission:'||b.id||':'||c.city from public.ed_v1_batches b cross join (values('Melbourne'),('Perth'),('Houston'),('London'),('Brisbane'),('Sydney'),('Phoenix'),('Adelaide')) c(city) where b.id=p_batch and b.submitted_at is not null
 ), ranked as (select a.*,row_number() over(partition by a.city order by a.occurred_at desc,a.activity_id desc) as position from activities a)
 select r.city,r.kind,r.title,r.event_count,r.occurred_at,r.activity_id,null::text from ranked r where r.position<=2
 union all
 select e.city,'attention',e.title,1,h.created_at,'attention:'||e.id,h.feedback
 from public.ed_v1_events e join lateral(select history.feedback,history.created_at from public.ed_v1_review_history history where history.event_id=e.id and history.action='request_changes' order by history.created_at desc,history.id desc limit 1)h on true
 where e.batch_id=p_batch and e.review_state='changes_requested';
end $$;
revoke all on function public.ed_v1_encoder_city_activity(uuid) from public,anon,authenticated;
grant execute on function public.ed_v1_encoder_city_activity(uuid) to authenticated;
commit;
