-- OPTIONAL: a separate forty-event fictional batch for testing. Existing drafts untouched.
-- Run after 002-submit-batch.sql. This is not real event research or approved output.
begin;
do $$
declare encoder uuid;batch uuid;c text;n integer;
begin
 if (select count(*) from public.ed_test_members where role='encoder')<>1 then raise exception 'Expected exactly one encoder';end if;
 if exists(select 1 from public.ed_v1_batches where label='[DUMMY] Automated submission test - 40 events') then raise exception 'Submission test batch already exists; use the existing batch';end if;
 select user_id into encoder from public.ed_test_members where role='encoder';
 insert into public.ed_v1_batches(label,start_date,end_date,assigned_to) values('[DUMMY] Automated submission test - 40 events','2027-01-09','2027-01-13',encoder) returning id into batch;
 foreach c in array array['Melbourne','Perth','Houston','London','Brisbane','Sydney','Phoenix','Adelaide'] loop
 for n in 1..5 loop
 insert into public.ed_v1_events(batch_id,created_by,city,source_url,title,description,venue,start_date,end_date,categories)
 values(batch,encoder,c,'https://example.com/'||lower(c)||'/dummy-'||n,'[DUMMY] '||c||' sample event '||n,'Fictional record for submission testing only. Not a verified event.','Example Hall '||n,'2027-01-09','2027-01-09',array['Family']);
 end loop;end loop;
end $$;
commit;
