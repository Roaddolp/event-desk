begin;
drop function public.ed_v1_bulk_approve(uuid,jsonb);
create function public.ed_v1_bulk_approve(p_batch uuid,p_city text,p_expected jsonb) returns integer language plpgsql security definer set search_path='' as $$
declare item public.ed_v1_events;n integer;
begin
 if not exists(select 1 from public.ed_test_members where user_id=auth.uid() and role='supervisor') then raise exception 'Supervisor only' using errcode='42501';end if;
 if p_city is null or p_city not in ('Melbourne','Perth','Houston','London','Brisbane','Sydney','Phoenix','Adelaide') then raise exception 'Choose one assigned city';end if;
 perform 1 from public.ed_v1_batches where id=p_batch for update;
 if not found then raise exception 'Assignment unavailable';end if;
 perform id from public.ed_v1_events where batch_id=p_batch and city=p_city order by id for update;
 select count(*) into n from public.ed_v1_events where batch_id=p_batch and city=p_city and status='submitted' and review_state='pending';
 if n=0 then raise exception 'No events awaiting review';end if;
 if jsonb_typeof(p_expected) is distinct from 'array' then raise exception 'Refresh and preview again';end if;
 if jsonb_array_length(p_expected)<>n or (select count(distinct x->>'id') from jsonb_array_elements(p_expected)x)<>n then raise exception 'Review list changed; refresh and preview again';end if;
 if exists(select 1 from public.ed_v1_events e where e.batch_id=p_batch and e.city=p_city and e.status='submitted' and e.review_state='pending' and not exists(select 1 from jsonb_array_elements(p_expected)x where x->>'id'=e.id::text and x->>'version'=e.version::text)) then raise exception 'Review list changed; refresh and preview again';end if;
 for item in select * from public.ed_v1_events where batch_id=p_batch and city=p_city and status='submitted' and review_state='pending' order by id loop
  perform public.ed_v1_review_event(item.id,item.version,'approve','Approved through city review',null);
 end loop;
 return n;
end $$;
revoke all on function public.ed_v1_bulk_approve(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.ed_v1_bulk_approve(uuid,text,jsonb) to authenticated;
commit;
