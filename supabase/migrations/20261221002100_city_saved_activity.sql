begin;
create function public.ed_v1_city_activity(p_batch uuid)
returns table(city text,kind text,title text,event_id uuid,event_count integer,occurred_at timestamptz,activity_id text)
language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.ed_test_members where user_id=auth.uid() and role='supervisor') then raise exception 'Supervisor only' using errcode='42501';end if;
 if not exists(select 1 from public.ed_v1_batches where id=p_batch) then raise exception 'Assignment unavailable';end if;
 return query
 with reviews as (
  select e.city,h.action,coalesce(h.snapshot->>'title',e.title) as event_title,e.id,h.created_at,h.actor_id,h.id as history_id,
   h.action='approve' and h.feedback in ('Approved through city review','Approved through batch review') as bulk
  from public.ed_v1_review_history h join public.ed_v1_events e on e.id=h.event_id
  where e.batch_id=p_batch and e.status='submitted' and h.action in ('approve','request_changes','resubmit')
 ), activities as (
  select r.city,r.action as kind,r.event_title as title,r.id as event_id,1::integer as event_count,r.created_at as occurred_at,'review:'||r.history_id as activity_id
  from reviews r where not r.bulk
  union all
  select r.city,'city_approved',null::text,null::uuid,count(*)::integer,r.created_at,'bulk:'||r.city||':'||r.actor_id||':'||r.created_at
  from reviews r where r.bulk group by r.city,r.actor_id,r.created_at
  union all
  select e.city,'publication_recorded',e.title,e.id,1,p.created_at,'publication:'||p.id
  from public.ed_v1_publications p join public.ed_v1_events e on e.id=p.event_id where e.batch_id=p_batch and e.status='submitted'
  union all
  select c.city,'batch_submitted',null::text,null::uuid,5,b.submitted_at,'submission:'||b.id||':'||c.city
  from public.ed_v1_batches b cross join (values('Melbourne'),('Perth'),('Houston'),('London'),('Brisbane'),('Sydney'),('Phoenix'),('Adelaide')) c(city)
  where b.id=p_batch and b.submitted_at is not null
 ), ranked as (
  select a.*,row_number() over(partition by a.city order by a.occurred_at desc,a.activity_id desc) as position from activities a
 )
 select r.city,r.kind,r.title,r.event_id,r.event_count,r.occurred_at,r.activity_id from ranked r where r.position<=2 order by r.city,r.position;
end $$;
revoke all on function public.ed_v1_city_activity(uuid) from public,anon,authenticated;
grant execute on function public.ed_v1_city_activity(uuid) to authenticated;
commit;
