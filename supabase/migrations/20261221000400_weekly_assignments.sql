begin;
create function public.ed_v1_assignment_encoders() returns table(user_id uuid,email text) language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.ed_test_members member where member.user_id=auth.uid() and member.role='supervisor') then raise exception 'Supervisor only' using errcode='42501';end if;
 return query select m.user_id,u.email::text from public.ed_test_members m join auth.users u on u.id=m.user_id where m.role='encoder' order by u.email;
end $$;
create function public.ed_v1_create_assignment(p_label text,p_start date,p_end date,p_encoder uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
 if not exists(select 1 from public.ed_test_members member where member.user_id=auth.uid() and member.role='supervisor') then raise exception 'Supervisor only' using errcode='42501';end if;
 if p_label is null or btrim(p_label)='' or length(p_label)>120 then raise exception 'Enter an assignment label (1–120 characters)';end if;
 if p_start is null or p_end is null or p_end<p_start then raise exception 'Choose a valid date range';end if;
 -- Serialize creation for this encoder, including concurrent double clicks.
 perform 1 from public.ed_test_members where user_id=p_encoder and role='encoder' for update;
 if not found then raise exception 'Choose an authorized encoder';end if;
 if exists(select 1 from public.ed_v1_batches where assigned_to=p_encoder and start_date<=p_end and end_date>=p_start) then raise exception 'This encoder already has an assignment overlapping these dates';end if;
 insert into public.ed_v1_batches(label,start_date,end_date,assigned_to) values(btrim(p_label),p_start,p_end,p_encoder) returning id into result;
 return result;
end $$;
revoke all on function public.ed_v1_assignment_encoders() from public,anon,authenticated;
revoke all on function public.ed_v1_create_assignment(text,date,date,uuid) from public,anon,authenticated;
grant execute on function public.ed_v1_assignment_encoders() to authenticated;
grant execute on function public.ed_v1_create_assignment(text,date,date,uuid) to authenticated;
commit;
