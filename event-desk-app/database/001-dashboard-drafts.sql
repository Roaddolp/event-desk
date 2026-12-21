-- Run ONCE on event-desk-dev after the earlier ed_test_members membership setup.
-- New v1 tables only. Existing shared-saving test tables/data remain untouched.
begin;
create table public.ed_v1_batches (
 id uuid primary key default gen_random_uuid(),
 label text not null,
 start_date date not null,
 end_date date not null check(end_date>=start_date),
 assigned_to uuid not null references auth.users(id),
 dummy_only boolean not null default true check(dummy_only)
);
create table public.ed_v1_events (
 id uuid primary key default gen_random_uuid(),
 batch_id uuid not null references public.ed_v1_batches(id),
 created_by uuid not null references auth.users(id),
 city text not null check(city in ('Melbourne','Perth','Houston','London','Brisbane','Sydney','Phoenix','Adelaide')),
 source_url text not null check(source_url ~ '^https?://[^[:space:]]+$'),
 title text not null default '' check(length(title)<=200),
 description text not null default '',venue text not null default '',
 start_date date,end_date date,
 categories text[] not null default '{}' check(categories <@ array['Art','Convention','Exhibition','Family','Festival','Food','Library','Market','Music','Outdoor','Pets','Sport','Theatre']::text[]),
 status text not null default 'draft' check(status in ('draft','submitted')),
 version integer not null default 1,
 updated_at timestamptz not null default now(),
 check(end_date is null or start_date is null or end_date>=start_date),
 unique(batch_id,source_url)
);
alter table public.ed_v1_batches enable row level security;
alter table public.ed_v1_events enable row level security;
revoke all on public.ed_v1_batches,public.ed_v1_events from public,anon,authenticated;
grant select on public.ed_v1_batches,public.ed_v1_events to authenticated;
grant insert(batch_id,created_by,city,source_url,title,description,venue,start_date,end_date,categories) on public.ed_v1_events to authenticated;
grant update(city,source_url,title,description,venue,start_date,end_date,categories) on public.ed_v1_events to authenticated;
create policy batch_read on public.ed_v1_batches for select to authenticated using(
 exists(select 1 from public.ed_test_members m where m.user_id=(select auth.uid()) and (m.role='supervisor' or (m.role='encoder' and assigned_to=m.user_id)))
);
create policy event_read on public.ed_v1_events for select to authenticated using(
 exists(select 1 from public.ed_test_members m where m.user_id=(select auth.uid()) and ((m.role='encoder' and created_by=m.user_id) or (m.role='supervisor' and status='submitted')))
);
create policy draft_insert on public.ed_v1_events for insert to authenticated with check(
 status='draft' and created_by=(select auth.uid()) and
 exists(select 1 from public.ed_test_members m where m.user_id=(select auth.uid()) and m.role='encoder') and
 exists(select 1 from public.ed_v1_batches b where b.id=batch_id and b.assigned_to=(select auth.uid()))
);
create policy draft_update on public.ed_v1_events for update to authenticated using(
 status='draft' and created_by=(select auth.uid()) and exists(select 1 from public.ed_test_members m where m.user_id=(select auth.uid()) and m.role='encoder')
) with check(status='draft' and created_by=(select auth.uid()) and exists(select 1 from public.ed_v1_batches b where b.id=batch_id and b.assigned_to=(select auth.uid())));
-- Lock the batch row to serialize concurrent inserts/moves before counting five slots.
create function public.ed_v1_validate_draft() returns trigger language plpgsql security definer set search_path='' as $$
declare b public.ed_v1_batches; n integer;
begin
 select * into b from public.ed_v1_batches where id=new.batch_id for update;
 if not found then raise exception 'Unknown assignment';end if;
 if new.created_by<>b.assigned_to then raise exception 'Event owner must match assignment';end if;
 if (new.start_date is not null and (new.start_date<b.start_date or new.start_date>b.end_date)) or (new.end_date is not null and (new.end_date<b.start_date or new.end_date>b.end_date)) then raise exception 'Event dates must be within assignment';end if;
 select count(*) into n from public.ed_v1_events where batch_id=new.batch_id and city=new.city and id<>new.id;
 if n>=5 then raise exception 'City already has five events';end if;
 if tg_op='UPDATE' then new.version=old.version+1;else new.version=1;end if;
 new.updated_at=now();return new;
end $$;
revoke all on function public.ed_v1_validate_draft() from public,anon,authenticated;
create trigger validate_draft before insert or update on public.ed_v1_events for each row execute function public.ed_v1_validate_draft();
-- One fictional assignment for the one encoder already provisioned in the test.
do $$
declare encoder uuid;
begin
 if (select count(*) from public.ed_test_members where role='encoder')<>1 then raise exception 'Expected exactly one encoder membership. No migration changes committed.';end if;
 select user_id into encoder from public.ed_test_members where role='encoder';
 insert into public.ed_v1_batches(label,start_date,end_date,assigned_to) values ('Dummy weekly assignment','2027-01-02','2027-01-06',encoder);
end $$;
commit;
-- Status/ownership/version columns cannot be changed by browser users.
-- Submission will be implemented as a separate validated operation in the next milestone.
