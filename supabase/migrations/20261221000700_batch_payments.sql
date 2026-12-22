begin;
create table public.ed_v1_payments(batch_id uuid primary key references public.ed_v1_batches(id),amount numeric(12,2) not null check(amount>0),currency text not null check(currency in ('PHP','USD','AUD','GBP')),received_on date,proof_path text,paid boolean not null default false,version integer not null default 1,updated_by uuid not null references auth.users(id),updated_at timestamptz not null default now(),check(not paid or (received_on is not null and proof_path is not null)));
create table public.ed_v1_payment_history(id uuid primary key default gen_random_uuid(),batch_id uuid not null references public.ed_v1_batches(id),actor_id uuid not null references auth.users(id),snapshot jsonb not null,created_at timestamptz not null default now());
alter table public.ed_v1_payments enable row level security;
alter table public.ed_v1_payment_history enable row level security;
revoke all on public.ed_v1_payments,public.ed_v1_payment_history from public,anon,authenticated;
grant select on public.ed_v1_payments,public.ed_v1_payment_history to authenticated;
create policy visible_payment on public.ed_v1_payments for select to authenticated using(exists(select 1 from public.ed_v1_batches b where b.id=batch_id));
create policy visible_payment_history on public.ed_v1_payment_history for select to authenticated using(exists(select 1 from public.ed_v1_batches b where b.id=batch_id));
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('event-desk-payment-proofs','event-desk-payment-proofs',false,5242880,array['image/jpeg','image/png','application/pdf']);
create policy encoder_upload_payment_proof on storage.objects for insert to authenticated with check(bucket_id='event-desk-payment-proofs' and exists(select 1 from public.ed_v1_batches b join public.ed_test_members m on m.user_id=b.assigned_to where b.assigned_to=auth.uid() and m.role='encoder' and split_part(name,'/',1)=b.id::text));
create policy read_payment_proof on storage.objects for select to authenticated using(bucket_id='event-desk-payment-proofs' and (exists(select 1 from public.ed_v1_batches b join public.ed_test_members m on m.user_id=b.assigned_to where b.assigned_to=auth.uid() and m.role='encoder' and split_part(name,'/',1)=b.id::text) or exists(select 1 from public.ed_v1_payments p join public.ed_test_members m on m.user_id=auth.uid() where m.role='supervisor' and p.proof_path=name)));
create function public.ed_v1_save_payment(p_batch uuid,p_expected integer,p_amount numeric,p_currency text,p_received date,p_proof text,p_paid boolean) returns void language plpgsql security definer set search_path='' as $$
declare old public.ed_v1_payments;
begin
 perform 1 from public.ed_v1_batches b join public.ed_test_members m on m.user_id=b.assigned_to where b.id=p_batch and b.assigned_to=auth.uid() and m.role='encoder' for update of b;
 if not found then raise exception 'Assigned encoder only' using errcode='42501';end if;
 select * into old from public.ed_v1_payments where batch_id=p_batch;
 if coalesce(old.version,0)<>p_expected then raise exception 'Payment changed; refresh before retrying';end if;
 if p_paid is null or p_amount is null or p_amount<=0 or p_amount>=10000000000 or p_amount<>round(p_amount,2) or p_currency is null or p_currency not in ('PHP','USD','AUD','GBP') then raise exception 'Enter a positive amount (up to two decimals) and supported currency';end if;
 if old.paid and not p_paid then raise exception 'Paid records cannot be unmarked in this version';end if;
 if p_proof is not null and (split_part(p_proof,'/',1)<>p_batch::text or not exists(select 1 from storage.objects where bucket_id='event-desk-payment-proofs' and name=p_proof)) then raise exception 'Upload a proof for this assignment first';end if;
 if p_paid and (p_received is null or p_proof is null) then raise exception 'Date received and proof are required to mark paid';end if;
 insert into public.ed_v1_payments(batch_id,amount,currency,received_on,proof_path,paid,version,updated_by) values(p_batch,p_amount,p_currency,p_received,p_proof,p_paid,coalesce(old.version,0)+1,auth.uid()) on conflict(batch_id) do update set amount=excluded.amount,currency=excluded.currency,received_on=excluded.received_on,proof_path=excluded.proof_path,paid=excluded.paid,version=excluded.version,updated_by=excluded.updated_by,updated_at=now();
 insert into public.ed_v1_payment_history(batch_id,actor_id,snapshot) select p_batch,auth.uid(),to_jsonb(p) from public.ed_v1_payments p where p.batch_id=p_batch;
end $$;
revoke all on function public.ed_v1_save_payment(uuid,integer,numeric,text,date,text,boolean) from public,anon,authenticated;
grant execute on function public.ed_v1_save_payment(uuid,integer,numeric,text,date,text,boolean) to authenticated;
commit;
