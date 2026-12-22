import pg from 'pg';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {databaseTLS} from './database-tls.mjs';
import {reminderMessage,candidatesSQL,failureDiagnostic,deliveryMode,dummyCandidate,dummyMessage,smtpFailure} from './payment-reminder-core.mjs';
let stage='configuration';
let send=false,mode;
const allow=new Set((process.env.PAYMENT_TEST_RECIPIENTS??'').split(',').map(x=>x.trim().toLowerCase()).filter(Boolean));
const ref=process.env.SUPABASE_PROJECT_ID??'',host=process.env.SUPABASE_POOLER_HOST??'';
let db;

async function run(){
 if(process.env.SMTP_CHECK_ONLY==='true'){
  if(process.env.GITHUB_EVENT_NAME!=='workflow_dispatch')throw Error('Manual check only');
  stage='Gmail login check (no email sending)';
  if(!process.env.GMAIL_SENDER||!process.env.GMAIL_APP_PASSWORD)throw Error('Sender settings required');
  const result=spawnSync('python3',[fileURLToPath(new URL('./send-payment-email.py',import.meta.url))],{input:JSON.stringify({check_only:true}),encoding:'utf8',timeout:40000,env:process.env});
  if(result.status!==0)throw smtpFailure(result);
  console.log('Gmail login successful. No message submitted; no database or delivery logs changed.');return;
 }
 mode=deliveryMode(process.env);send=mode.send;
 if(!/^[a-z]{20}$/.test(ref)||!/^[-a-z0-9]+\.pooler\.supabase\.com$/.test(host))throw Error('Invalid database settings');
 if(send&&(!process.env.GMAIL_SENDER||!process.env.GMAIL_APP_PASSWORD||!allow.size))throw Error('Sender and explicit dummy-recipient allowlist required');
 db=new pg.Client({host,port:5432,user:`postgres.${ref}`,database:'postgres',password:process.env.SUPABASE_DB_PASSWORD,ssl:databaseTLS(process.env.SUPABASE_DB_CA_CERT),connectionTimeoutMillis:20000});
 stage='database connection';
 console.log('Checking database connection (TLS verification enabled).');
 await db.connect();
 stage='eligibility query';
 console.log('Database connected. Checking eligible batches and dummy recipients.');
 const candidates=(await db.query(candidatesSQL)).rows.filter(r=>allow.has(r.recipient_email)&&(!mode.test||dummyCandidate(r)));
 console.log(mode.test?'Mode: manual dummy test (separate from Sunday reminders).':'Mode: Sunday reminder.');
 if(!send){console.log(`DRY RUN: ${candidates.length} allowed batch-recipient pairs; ${mode.test?'dummy test available now':`Sunday sending window ${mode.date?'open':'closed'}`}. No email sent or delivery log written.`);return;}
 if(!mode.date){console.log('Outside Sunday 8 PM–midnight Philippine time. No email sent.');return;}
 if(mode.test&&(new Set(candidates.map(r=>r.id)).size>1||candidates.length>2))throw Error('Unexpected dummy test scope');
 if(candidates.length>50)throw Error('Unexpected reminder volume');
 let sent=0,skipped=0;
 for(const row of candidates){
  // Persist an attempt before SMTP. A crash/ambiguous response must not trigger
  // another automatic attempt for this batch/recipient/Sunday.
  stage='attempt reservation';
  const claim=await db.query(`insert into public.ed_v1_payment_reminders(batch_id,recipient_id,sunday,delivery_kind,status) values($1,$2,$3,$4,'attempting') on conflict(batch_id,recipient_id,sunday,delivery_kind) do nothing returning id`,[row.id,row.recipient_id,mode.date,mode.kind]);
  if(!claim.rowCount){skipped++;continue;}
  const id=claim.rows[0].id;
  try{
   stage='eligibility recheck';
   await db.query('begin');
   // Lock the batch and payment while checking/sending, so paid/archive/delete
   // transitions cannot overtake this decision.
   await db.query('select id from public.ed_v1_batches where id=$1 for update',[row.id]);
   await db.query('select batch_id from public.ed_v1_payments where batch_id=$1 for update',[row.id]);
   const current=(await db.query(`select * from (${candidatesSQL}) eligible where id=$1 and recipient_id=$2`,[row.id,row.recipient_id])).rows[0];
   if(!current||!allow.has(current.recipient_email)||(mode.test&&!dummyCandidate(current))){await db.query("update public.ed_v1_payment_reminders set status='skipped' where id=$1",[id]);await db.query('commit');skipped++;continue;}
   stage='SMTP acceptance';
   const result=spawnSync('python3',[fileURLToPath(new URL('./send-payment-email.py',import.meta.url))],{input:JSON.stringify({to:current.recipient_email,...(mode.test?dummyMessage(current):reminderMessage(current))}),encoding:'utf8',timeout:40000,env:process.env});
   if(result.status!==0)throw smtpFailure(result);
   stage='delivery log update';
   await db.query("update public.ed_v1_payment_reminders set status='sent',sent_at=now() where id=$1",[id]);
   await db.query('commit');sent++;
  }catch(error){
   await db.query('rollback');
   await db.query("update public.ed_v1_payment_reminders set status='uncertain' where id=$1",[id]);
   throw error;
  }
 }
 console.log(`Reminder run complete: ${sent} accepted by SMTP; ${skipped} skipped. Delivery to inbox is not guaranteed.`);
}
try{await run();}catch(error){console.error(failureDiagnostic(stage,error));console.error(process.env.SMTP_CHECK_ONLY==='true'?'Login-only check: no message submitted or delivery logs changed.':send?'Send mode: check Inbox/Spam and delivery logs before retrying.':'DRY RUN failed before any email sending. No SMTP connection was attempted.');process.exitCode=1;}finally{await db?.end();}
