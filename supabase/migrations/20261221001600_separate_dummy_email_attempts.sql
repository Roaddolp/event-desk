begin;
alter table public.ed_v1_payment_reminders add column delivery_kind text not null default 'scheduled'
 check(delivery_kind in ('scheduled','dummy_test'));
alter table public.ed_v1_payment_reminders drop constraint ed_v1_payment_reminders_batch_id_recipient_id_sunday_key;
alter table public.ed_v1_payment_reminders add unique(batch_id,recipient_id,sunday,delivery_kind);
commit;
