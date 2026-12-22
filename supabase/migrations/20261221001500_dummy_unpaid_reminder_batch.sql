-- User-authorized isolated email-test fixture. No existing records are updated.
-- Does not send email, enable schedules, or create payment/proof records.
begin;
do $$
declare
 encoder uuid; batch uuid; first_day date; c text; n integer;
 expected jsonb; previous_subject text;
begin
 if (select count(*) from public.ed_test_members where role='encoder')<>1 then
  raise exception 'Reminder fixture requires exactly one authorized test encoder';
 end if;
 if exists(select 1 from public.ed_v1_batches where label='[DUMMY] Unpaid email reminder test - 40 events') then
  raise exception 'Reminder test batch already exists; existing records were not changed';
 end if;
 select user_id into encoder from public.ed_test_members where role='encoder' for update;
 -- Start on a Monday after every existing assignment for this encoder,
 -- including archived assignments, so no current work overlaps.
 select coalesce(max(end_date)+1,date '2027-02-01') into first_day
 from public.ed_v1_batches where assigned_to=encoder;
 first_day=first_day+((8-extract(isodow from first_day)::integer)%7);
 insert into public.ed_v1_batches(label,start_date,end_date,assigned_to)
 values('[DUMMY] Unpaid email reminder test - 40 events',first_day,first_day+6,encoder)
 returning id into batch;
 foreach c in array array['Melbourne','Perth','Houston','London','Brisbane','Sydney','Phoenix','Adelaide'] loop
  for n in 1..5 loop
   insert into public.ed_v1_events(batch_id,created_by,city,source_url,title,description,venue,start_date,end_date,categories)
   values(batch,encoder,c,'https://example.com/reminder-test/'||lower(c)||'/'||n,
    '[DUMMY] '||c||' email test event '||n,
    'Fictional event for payment reminder testing only. Not for publication.',
    'Dummy Test Hall '||n,first_day,first_day,array['Family']);
  end loop;
 end loop;
 select jsonb_agg(jsonb_build_object('id',id,'version',version) order by id)
 into expected from public.ed_v1_events where batch_id=batch;
 -- Use the existing validated submission function; preserve caller identity.
 previous_subject=current_setting('request.jwt.claim.sub',true);
 perform set_config('request.jwt.claim.sub',encoder::text,true);
 perform public.ed_v1_submit_batch(batch,expected);
 perform set_config('request.jwt.claim.sub',coalesce(previous_subject,''),true);
end $$;
commit;
