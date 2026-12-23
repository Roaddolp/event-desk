begin;
-- Read-only preparation. Copying stages a file; only the existing payment RPC
-- can save a payment or mark it paid, with its version/date/amount checks.
create function public.ed_v1_chat_payment_source(p_attachment uuid,p_batch uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare a public.ed_v1_chat_attachments;t public.ed_v1_chat_threads;b public.ed_v1_batches;p public.ed_v1_payments;destination text;copied boolean;
begin
 if not exists(select 1 from public.ed_test_members where user_id=auth.uid() and role='encoder') then raise exception 'Assigned encoder only' using errcode='42501';end if;
 select * into b from public.ed_v1_batches where id=p_batch and assigned_to=auth.uid() and archived_at is null and deletion_started_at is null for update;
 if not found then raise exception 'Choose an active assignment assigned to you' using errcode='42501';end if;
 select * into a from public.ed_v1_chat_attachments where id=p_attachment;
 if not found or not public.ed_v1_chat_access(a.thread_id) then raise exception 'Chat attachment unavailable' using errcode='42501';end if;
 select * into t from public.ed_v1_chat_threads where id=a.thread_id;
 if t.encoder_id<>auth.uid() or (t.batch_id is not null and t.batch_id<>b.id) then raise exception 'Use the payment form for this conversation assignment' using errcode='42501';end if;
 if not exists(select 1 from public.ed_v1_chat_messages where thread_id=t.id and attachment_id=a.id) then raise exception 'Send the attachment in chat first';end if;
 if not exists(select 1 from storage.objects o where o.bucket_id='event-desk-chat-files' and o.name=a.path and o.metadata->>'mimetype'=a.mime and (o.metadata->>'size')::bigint=a.bytes) then raise exception 'Chat file is missing or incomplete';end if;
 destination=b.id::text||'/chat-'||a.id::text||case a.mime when 'image/jpeg' then '.jpg' when 'image/png' then '.png' else '.pdf' end;
 select exists(select 1 from storage.objects where bucket_id='event-desk-payment-proofs' and name=destination) into copied;
 if copied and not exists(select 1 from storage.objects o where o.bucket_id='event-desk-payment-proofs' and o.name=destination and o.metadata->>'mimetype'=a.mime and (o.metadata->>'size')::bigint=a.bytes) then raise exception 'Existing proof copy does not match this attachment';end if;
 select * into p from public.ed_v1_payments where batch_id=b.id;
 return jsonb_build_object('attachment_id',a.id,'batch_id',b.id,'batch_label',b.label,'name',a.name,'source_path',a.path,'target_path',destination,'copied',copied,'expected_version',coalesce(p.version,0),'previous_proof',p.proof_path);
end $$;
revoke all on function public.ed_v1_chat_payment_source(uuid,uuid) from public,anon,authenticated;
grant execute on function public.ed_v1_chat_payment_source(uuid,uuid) to authenticated;
commit;
