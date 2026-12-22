begin;
drop trigger notify_publication on public.ed_v1_publications;
drop function public.ed_v1_notify_publication();
create or replace function public.ed_v1_notify_batch() returns trigger language plpgsql security definer set search_path='' as $$
declare kind text;msg text;recipient_role text:='encoder';target text:='assignment';flt text:='all';
begin
 if tg_op='INSERT' then kind='assignment_created';msg='New assignment: '||new.label;
 elsif old.submitted_at is null and new.submitted_at is not null then kind='batch_submitted';msg='40 events ready for review: '||new.label;recipient_role='supervisor';target='events';flt='awaiting_review';
 elsif old.archived_at is distinct from new.archived_at then return new;
 elsif (old.working_start_date,old.working_end_date) is distinct from (new.working_start_date,new.working_end_date) then kind='working_period_updated';msg='Working period updated: '||new.label;
 else return new;end if;
 perform public.ed_v1_notify(new.id,null,null,recipient_role,target,flt,kind,msg,'batch:'||new.id||':'||txid_current());
 return new;
end $$;
revoke all on function public.ed_v1_notify_batch() from public,anon,authenticated;
-- Historical notifications and all publishing/archive records are preserved.
commit;
