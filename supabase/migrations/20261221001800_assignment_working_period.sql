begin;
alter table public.ed_v1_batches add column working_start_date date,add column working_end_date date;
alter table public.ed_v1_batches add constraint assignment_working_period_valid check(
 (working_start_date is null and working_end_date is null) or
 (working_start_date is not null and working_end_date is not null and working_end_date>=working_start_date));
-- Existing start_date/end_date remain event coverage. Never infer working dates.
create function public.ed_v1_set_working_period(p_batch uuid,p_start date,p_end date,p_expected_start date,p_expected_end date)
returns void language plpgsql security definer set search_path='' as $$
declare b public.ed_v1_batches;
begin
 if not exists(select 1 from public.ed_test_members where user_id=auth.uid() and role='supervisor') then raise exception 'Supervisor only' using errcode='42501';end if;
 select * into b from public.ed_v1_batches where id=p_batch for update;
 if not found then raise exception 'Assignment unavailable';end if;
 if b.archived_at is not null or b.deletion_started_at is not null then raise exception 'Archived assignment is read-only';end if;
 if b.working_start_date is distinct from p_expected_start or b.working_end_date is distinct from p_expected_end then raise exception 'Working period changed; refresh before retrying';end if;
 if (p_start is null)<>(p_end is null) or (p_start is not null and p_end<p_start) then raise exception 'Enter both working dates in a valid order, or leave both empty';end if;
 update public.ed_v1_batches set working_start_date=p_start,working_end_date=p_end where id=p_batch;
end $$;
create function public.ed_v1_create_assignment(p_label text,p_start date,p_end date,p_encoder uuid,p_working_start date,p_working_end date)
returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
 -- Existing creation checks still enforce role, encoder and coverage overlap.
 result=public.ed_v1_create_assignment(p_label,p_start,p_end,p_encoder);
 perform public.ed_v1_set_working_period(result,p_working_start,p_working_end,null,null);
 return result;
end $$;
revoke all on function public.ed_v1_set_working_period(uuid,date,date,date,date) from public,anon,authenticated;
revoke all on function public.ed_v1_create_assignment(text,date,date,uuid,date,date) from public,anon,authenticated;
grant execute on function public.ed_v1_set_working_period(uuid,date,date,date,date) to authenticated;
grant execute on function public.ed_v1_create_assignment(text,date,date,uuid,date,date) to authenticated;
commit;
