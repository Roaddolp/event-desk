-- Adoption checkpoint for the EXISTING event-desk-dev project only.
-- Does not replay manual 001/002, seed data, or recreate tables.
-- Not a full schema snapshot: a fresh database requires a separate bootstrap.
do $$
begin
 if to_regclass('public.ed_test_members') is null
 or to_regclass('public.ed_v1_batches') is null
 or to_regclass('public.ed_v1_events') is null
 or to_regprocedure('public.ed_v1_submit_batch(uuid,jsonb)') is null
 then raise exception 'Expected existing Event Desk setup is missing; stopping adoption'; end if;
 if (select count(*) from information_schema.columns where table_schema='public'
 and table_name='ed_v1_batches' and column_name in ('submitted_at','submitted_by'))<>2
 then raise exception 'Submission columns missing; stopping adoption'; end if;
 if exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relname in ('ed_test_members','ed_v1_batches','ed_v1_events')
 and not c.relrowsecurity)
 then raise exception 'Expected row security is disabled; stopping adoption'; end if;
end $$;
