begin;
-- Preserve amounts; never reinterpret a previously saved foreign-currency payment.
do $$begin if exists(select 1 from public.ed_v1_payments where currency<>'PHP') then raise exception 'Existing non-PHP payments need review before enabling peso-only payments';end if;end $$;
alter table public.ed_v1_payments add constraint payment_currency_peso_only check(currency='PHP');
create function public.ed_v1_batch_progress(p_batch uuid) returns table(city text,saved bigint,complete bigint,submitted bigint,approved bigint,changes bigint,pending bigint) language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.ed_v1_batches b join public.ed_test_members m on m.user_id=auth.uid() where b.id=p_batch and (m.role='supervisor' or (m.role='encoder' and b.assigned_to=m.user_id))) then raise exception 'Assignment unavailable' using errcode='42501';end if;
 return query select cities.name,count(e.id),count(e.id) filter(where e.title ~ '[^[:space:]]' and e.description ~ '[^[:space:]]' and e.venue ~ '[^[:space:]]' and e.start_date is not null and e.end_date is not null and cardinality(e.categories)>0),count(e.id) filter(where e.status='submitted'),count(e.id) filter(where e.review_state='approved'),count(e.id) filter(where e.review_state='changes_requested'),count(e.id) filter(where e.status='submitted' and e.review_state='pending')
 from (values('Melbourne'),('Perth'),('Houston'),('London'),('Brisbane'),('Sydney'),('Phoenix'),('Adelaide')) cities(name) left join public.ed_v1_events e on e.batch_id=p_batch and e.city=cities.name group by cities.name;
end $$;
revoke all on function public.ed_v1_batch_progress(uuid) from public,anon,authenticated;
grant execute on function public.ed_v1_batch_progress(uuid) to authenticated;
commit;
