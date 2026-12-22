begin;
create table public.ed_v1_publications(id uuid primary key default gen_random_uuid(),event_id uuid not null references public.ed_v1_events(id),url text not null check(url ~ '^https://([a-zA-Z0-9-]+\.)?facebook\.com/[^[:space:]]+$'),destination text not null check(length(btrim(destination)) between 1 and 120),published_on date not null,created_by uuid not null references auth.users(id),created_at timestamptz not null default now(),unique(event_id,url));
alter table public.ed_v1_publications enable row level security;
revoke all on public.ed_v1_publications from public,anon,authenticated;
grant select on public.ed_v1_publications to authenticated;
create policy visible_publication on public.ed_v1_publications for select to authenticated using(exists(select 1 from public.ed_v1_events e where e.id=event_id));
create function public.ed_v1_record_publication(p_event uuid,p_url text,p_destination text,p_date date) returns void language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.ed_test_members where user_id=auth.uid() and role='supervisor') then raise exception 'Supervisor only' using errcode='42501';end if;
 perform 1 from public.ed_v1_events where id=p_event and status='submitted' and review_state='approved' for update;
 if not found then raise exception 'Approve the event before recording publication';end if;
 insert into public.ed_v1_publications(event_id,url,destination,published_on,created_by) values(p_event,btrim(p_url),btrim(p_destination),p_date,auth.uid());
end $$;
revoke all on function public.ed_v1_record_publication(uuid,text,text,date) from public,anon,authenticated;
grant execute on function public.ed_v1_record_publication(uuid,text,text,date) to authenticated;
commit;
