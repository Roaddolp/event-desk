-- User-authorized fixture: prepare only the existing, empty Week 3 DUMMY TEST.
-- No payment records are created or changed. No email is sent.
begin;
do $$
declare
 b public.ed_v1_batches; supervisor uuid; previous_subject text;
 c text; n integer; expected jsonb;
begin
 if (select count(*) from public.ed_v1_batches where lower(label)='week 3 dummy test')<>1 then
  raise exception 'Expected exactly one Week 3 DUMMY TEST; nothing changed';
 end if;
 select * into b from public.ed_v1_batches where lower(label)='week 3 dummy test' for update;
 if not b.dummy_only or b.submitted_at is not null or b.deletion_started_at is not null
    or b.start_date<>date '2027-01-14' or b.end_date<>date '2027-01-19'
    or not exists(select 1 from public.ed_test_members where user_id=b.assigned_to and role='encoder')
    or exists(select 1 from public.ed_v1_events where batch_id=b.id)
    or exists(select 1 from public.ed_v1_payments where batch_id=b.id) then
  raise exception 'Dummy fixture prerequisites changed; existing work and payments were preserved';
 end if;
 previous_subject=current_setting('request.jwt.claim.sub',true);
 if b.archived_at is not null then
  select user_id into supervisor from public.ed_test_members where role='supervisor' order by user_id limit 1;
  if supervisor is null then raise exception 'Test supervisor unavailable';end if;
  perform set_config('request.jwt.claim.sub',supervisor::text,true);
  perform public.ed_v1_archive_assignment(b.id,false,true);
 end if;
 perform set_config('request.jwt.claim.sub',b.assigned_to::text,true);
 foreach c in array array['Melbourne','Perth','Houston','London','Brisbane','Sydney','Phoenix','Adelaide'] loop
  for n in 1..5 loop
   insert into public.ed_v1_events(batch_id,created_by,city,source_url,title,description,venue,start_date,end_date,categories)
   values(b.id,b.assigned_to,c,'https://example.com/week-three-dummy/'||lower(c)||'/'||n,
    '[DUMMY] '||c||' preview test event '||n,
    'Fictional event for manual payment email preview testing only. Not for publication.',
    'Dummy Test Hall '||n,b.start_date,b.start_date,array['Family']);
  end loop;
 end loop;
 select jsonb_agg(jsonb_build_object('id',id,'version',version) order by id) into expected
 from public.ed_v1_events where batch_id=b.id;
 perform public.ed_v1_submit_batch(b.id,expected);
 perform set_config('request.jwt.claim.sub',coalesce(previous_subject,''),true);
end $$;
commit;
