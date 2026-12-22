import {test} from 'node:test';
import assert from 'node:assert/strict';
import {rootCertificates} from 'node:tls';
// @ts-ignore Server-only TLS configuration.
import {databaseTLS} from '../scripts/database-tls.mjs';
import {paymentFollowup,emailDraftLink} from '../src/payment-reminders.ts';
import {demoBatch} from '../src/domain.ts';
// @ts-ignore Shared pure JS scheduler helper.
import {sundayWindow,reminderMessage,failureDiagnostic} from '../scripts/payment-reminder-core.mjs';
test('database certificate is required and never disables certificate verification',()=>{
 assert.throws(()=>databaseTLS(undefined),{code:'DATABASE_CA_REQUIRED'});
 assert.throws(()=>databaseTLS('not a certificate'),{code:'DATABASE_CA_INVALID'});
 assert.throws(()=>databaseTLS('-----BEGIN CERTIFICATE-----\nbroken\n-----END CERTIFICATE-----'),{code:'DATABASE_CA_INVALID'});
 const ssl=databaseTLS(`\n${rootCertificates[0]}\n`);
 assert.equal(ssl.ca,rootCertificates[0].trim());
 assert.equal(ssl.rejectUnauthorized,true);
 assert(failureDiagnostic('configuration',{code:'DATABASE_CA_REQUIRED'}).includes('SUPABASE_DB_CA_CERT'));
});
test('Sunday window uses Philippine time and does not send before 8 PM or on Monday',()=>{
 assert.equal(sundayWindow(new Date('2027-01-03T11:59:59Z')),null);
 assert.equal(sundayWindow(new Date('2027-01-03T12:00:00Z')),'2027-01-03');
 assert.equal(sundayWindow(new Date('2027-01-03T15:59:59Z')),'2027-01-03');
 assert.equal(sundayWindow(new Date('2027-01-03T16:00:00Z')),null);
 assert.equal(sundayWindow(new Date('2027-01-04T12:00:00Z')),null);
});
test('manual follow-up is an encoded draft with no invented amount or due date',()=>{
 const draft=paymentFollowup({...demoBatch,label:'Test & batch #1'});
 const url=new URL(emailDraftLink(['dummy@example.com'],draft.subject,draft.body));
 assert.equal(url.protocol,'mailto:');assert.equal(url.searchParams.get('subject'),draft.subject);assert.equal(url.searchParams.get('body'),draft.body);
 assert(!draft.body.includes('Recorded amount'));assert(!draft.body.includes('overdue'));
 assert(paymentFollowup(demoBatch,123.45).body.includes('PHP 123.45'));
 assert.throws(()=>emailDraftLink(['bad\r\nBcc:other@example.com'],'',''));
});
test('automatic reminder reports unpaid app status without asserting an agreed payment deadline',()=>{
 const mail=reminderMessage({label:'Dummy batch',start_date:'2027-01-02',end_date:'2027-01-06',amount:null});
 assert(mail.body.includes('not yet marked paid'));assert(!mail.body.includes('Recorded amount'));assert(mail.body.includes('not a formal overdue notice'));
});
test('diagnostics report safe codes and stages without exposing raw errors or credentials',()=>{
 const output=failureDiagnostic('database connection',{code:'SELF_SIGNED_CERT_IN_CHAIN',message:'SECRET_PASSWORD secret@example.com'});
 assert(output.includes('SELF_SIGNED_CERT_IN_CHAIN'));assert(output.includes('database connection'));assert(!output.includes('SECRET_PASSWORD'));assert(!output.includes('secret@example.com'));
 assert(!failureDiagnostic('configuration',{code:'SECRET_PASSWORD',message:'SECRET_PASSWORD'}).includes('SECRET_PASSWORD'));
});
