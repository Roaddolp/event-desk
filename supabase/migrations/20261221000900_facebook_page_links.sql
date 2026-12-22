begin;
create table public.ed_v1_facebook_links(id uuid primary key default gen_random_uuid(),city text not null check(city in ('Melbourne','Perth','Houston','London','Brisbane','Sydney','Phoenix','Adelaide')),url text not null check(url ~ '^https://([a-zA-Z0-9-]+\.)?facebook\.com/[^[:space:]]*$'),label text not null default '' check(length(label)<=120),active boolean not null default true,version integer not null default 1,updated_by uuid not null references auth.users(id),updated_at timestamptz not null default now(),unique(city,url));
alter table public.ed_v1_facebook_links enable row level security;
revoke all on public.ed_v1_facebook_links from public,anon,authenticated;
grant select on public.ed_v1_facebook_links to authenticated;
create policy members_read_facebook on public.ed_v1_facebook_links for select to authenticated using(exists(select 1 from public.ed_test_members where user_id=auth.uid()));
create function public.ed_v1_save_facebook(p_id uuid,p_expected integer,p_city text,p_url text,p_label text,p_active boolean) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
 if not exists(select 1 from public.ed_test_members where user_id=auth.uid() and role='supervisor') then raise exception 'Supervisor only' using errcode='42501';end if;
 if p_id is null then
  insert into public.ed_v1_facebook_links(city,url,label,active,updated_by) values(p_city,btrim(p_url),btrim(coalesce(p_label,'')),true,auth.uid()) returning id into result;
 else
  update public.ed_v1_facebook_links set city=p_city,url=btrim(p_url),label=btrim(coalesce(p_label,'')),active=p_active,version=version+1,updated_at=now(),updated_by=auth.uid() where id=p_id and version=p_expected returning id into result;
  if result is null then raise exception 'Link changed; refresh and try again';end if;
 end if;
 return result;
end $$;
revoke all on function public.ed_v1_save_facebook(uuid,integer,text,text,text,boolean) from public,anon,authenticated;
grant execute on function public.ed_v1_save_facebook(uuid,integer,text,text,text,boolean) to authenticated;
commit;
