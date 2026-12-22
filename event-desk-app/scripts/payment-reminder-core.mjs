export function sundayWindow(now=new Date()){
 const parts=Object.fromEntries(new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Manila',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',hourCycle:'h23'}).formatToParts(now).map(p=>[p.type,p.value]));
 const date=`${parts.year}-${parts.month}-${parts.day}`;
 return new Date(`${date}T00:00:00Z`).getUTCDay()===0&&Number(parts.hour)>=20?date:null;
}
export function reminderMessage(row){return {subject:`Event Desk payment reminder: ${row.label}`,body:`Good day,\n\nThis is the Sunday payment reminder for ${row.label}.\nDate range: ${row.start_date} to ${row.end_date}\n${row.amount!==null?`Recorded amount: PHP ${Number(row.amount).toFixed(2)}\n`:''}\nThe batch is submitted and is not yet marked paid in Event Desk. Please check the payment status. If payment has already been received, the encoder can update the record and attach proof.\n\nThis reminder is not a formal overdue notice.\n\nEvent Desk — dummy-account test`};}

export const candidatesSQL=`select b.id,b.label,b.start_date::text,b.end_date::text,p.amount,m.user_id as recipient_id,lower(u.email) as recipient_email from public.ed_v1_batches b left join public.ed_v1_payments p on p.batch_id=b.id join public.ed_test_members m on (m.role='supervisor' or (m.role='encoder' and m.user_id=b.assigned_to)) join auth.users u on u.id=m.user_id where b.submitted_at is not null and b.submitted_at<=now() and b.archived_at is null and b.deletion_started_at is null and not coalesce(p.paid,false) and u.email is not null order by b.id,m.user_id`;
