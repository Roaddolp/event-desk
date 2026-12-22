begin;
create function public.ed_v1_record_post_link(p_event uuid,p_url text) returns void language plpgsql security definer set search_path='' as $$
begin
 -- Retain the original RPC for compatibility. Date here is record-entry date,
 -- not a claim about when Facebook publication actually occurred.
 perform public.ed_v1_record_publication(p_event,p_url,'Facebook post',current_date);
end $$;
revoke all on function public.ed_v1_record_post_link(uuid,text) from public,anon,authenticated;
grant execute on function public.ed_v1_record_post_link(uuid,text) to authenticated;
commit;
