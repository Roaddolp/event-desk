export function sundayWindow(now=new Date()){
 const parts=Object.fromEntries(new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Manila',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',hourCycle:'h23'}).formatToParts(now).map(p=>[p.type,p.value]));
 const date=`${parts.year}-${parts.month}-${parts.day}`;
 return new Date(`${date}T00:00:00Z`).getUTCDay()===0&&Number(parts.hour)>=20?date:null;
}
export function reminderMessage(row){return {subject:`Event Desk payment reminder: ${row.label}`,body:`Good day,\n\nThis is the Sunday payment reminder for ${row.label}.\nDate range: ${row.start_date} to ${row.end_date}\n${row.amount!==null?`Recorded amount: PHP ${Number(row.amount).toFixed(2)}\n`:''}\nThe batch is submitted and is not yet marked paid in Event Desk. Please check the payment status. If payment has already been received, the encoder can update the record and attach proof.\n\nThis reminder is not a formal overdue notice.\n\nEvent Desk — dummy-account test`};}

export const candidatesSQL=`select b.id,b.label,b.dummy_only,b.start_date::text,b.end_date::text,p.amount,m.user_id as recipient_id,lower(u.email) as recipient_email from public.ed_v1_batches b left join public.ed_v1_payments p on p.batch_id=b.id join public.ed_test_members m on (m.role='supervisor' or (m.role='encoder' and m.user_id=b.assigned_to)) join auth.users u on u.id=m.user_id where b.submitted_at is not null and b.submitted_at<=now() and b.archived_at is null and b.deletion_started_at is null and not coalesce(p.paid,false) and u.email is not null order by b.id,m.user_id`;
export function dummyCandidate(row){return row.dummy_only===true&&row.label==='[DUMMY] Unpaid email reminder test - 40 events';}
export function deliveryMode(env,now=new Date()){
 const test=env.DUMMY_TEST_MODE==='true';
 if(test&&env.GITHUB_EVENT_NAME!=='workflow_dispatch')throw Error('Dummy test requires manual dispatch');
 return {test,send:test?env.DUMMY_TEST_SEND==='true':env.REMINDER_SEND==='true',kind:test?'dummy_test':'scheduled',date:test?new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Manila',year:'numeric',month:'2-digit',day:'2-digit'}).format(now):sundayWindow(now)};
}
export function dummyMessage(row){const message=reminderMessage(row);return {subject:`[DUMMY TEST] ${message.subject}`,body:message.body.replace('This is the Sunday payment reminder','This is a manually requested dummy email test. It does not change the Sunday reminder schedule.\n\nPayment reminder')};}
export function failureDiagnostic(stage,error){
 const hints={SMTP_AUTH_REJECTED:'Gmail rejected the sender login. Check GMAIL_SENDER and its matching App Password.',SMTP_CERT_UNTRUSTED:'Gmail TLS certificate verification failed.',SMTP_RECIPIENT_REJECTED:'Gmail rejected the recipient.',SMTP_SENDER_REJECTED:'Gmail rejected the sender.',SMTP_MESSAGE_REJECTED:'Gmail rejected the message.',SMTP_TIMEOUT:'Gmail connection timed out; acceptance may be uncertain.',SMTP_CONNECTION_FAILED:'Gmail connection failed or disconnected.',SMTP_UNCLASSIFIED:'Email acceptance could not be confirmed.',DATABASE_CA_REQUIRED:'Save the downloaded Supabase database CA PEM as GitHub secret SUPABASE_DB_CA_CERT.',DATABASE_CA_INVALID:'SUPABASE_DB_CA_CERT must contain the complete downloaded PEM certificate.',SELF_SIGNED_CERT_IN_CHAIN:'Database TLS certificate chain is not trusted.',DEPTH_ZERO_SELF_SIGNED_CERT:'Database TLS certificate is not trusted.',UNABLE_TO_VERIFY_LEAF_SIGNATURE:'Database TLS certificate chain could not be verified.',UNABLE_TO_GET_ISSUER_CERT_LOCALLY:'Database TLS issuer certificate is missing.',CERT_HAS_EXPIRED:'Database TLS certificate has expired.',ERR_TLS_CERT_ALTNAME_INVALID:'Database TLS hostname validation failed.',ENOTFOUND:'Database hostname could not be resolved.',ETIMEDOUT:'Database connection timed out.',ECONNREFUSED:'Database connection was refused.',ENETUNREACH:'Database network is unreachable.','28P01':'Database authentication rejected the password.','42P01':'A required database table is missing.','42703':'A required database column is missing.','42501':'Database permission was denied.'};
 const code=Object.hasOwn(hints,error?.code)?error.code:'UNCLASSIFIED';
 return `Reminder failure at ${stage}: ${code}. ${hints[code]??'Check the settings for this stage; sensitive error text is intentionally hidden.'}`;
}

export function smtpFailure(result){
 const allowed=['SMTP_AUTH_REJECTED','SMTP_CERT_UNTRUSTED','SMTP_RECIPIENT_REJECTED','SMTP_SENDER_REJECTED','SMTP_MESSAGE_REJECTED','SMTP_TIMEOUT','SMTP_CONNECTION_FAILED'];
 let code='SMTP_UNCLASSIFIED';try{const parsed=JSON.parse(result.stdout??'');if(allowed.includes(parsed.code))code=parsed.code;}catch{}
 return Object.assign(new Error('Email acceptance unconfirmed'),{code});
}
