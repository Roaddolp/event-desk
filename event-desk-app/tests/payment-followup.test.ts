import {test} from 'node:test';import assert from 'node:assert/strict';
import {paymentStatus} from '../src/payment-status.ts';
import {deliverManual,dummyAllowlist,smtpFailure} from '../../supabase/functions/payment-followup/delivery.ts';
test('payment status becomes awaiting payment only after submission; paid takes precedence',()=>{
 assert.equal(paymentStatus(false,false,false),'Not submitted');assert.equal(paymentStatus(true,false,false),'Awaiting payment');assert.equal(paymentStatus(true,false,true),'Awaiting payment');assert.equal(paymentStatus(false,true,true),'Paid');assert.equal(paymentStatus(true,true,true),'Paid');
});
test('dummy allowlist normalizes configured recipients and rejects header injection',()=>{
 assert.deepEqual(dummyAllowlist('Dummy@example.com, dummy@example.com; another@example.com'),['dummy@example.com','another@example.com']);assert.throws(()=>dummyAllowlist(''));assert.throws(()=>dummyAllowlist('a@example.com\r\nBcc: outside@example.com'));
});
function fake(){let claimed=false,sends=0,verifies=0;const outcomes:any[]=[];return {outcomes,get sends(){return sends;},get verifies(){return verifies;},deps:{allowed:['dummy@example.com'],claim:async()=>{const first=!claimed;claimed=true;return {dispatch:first,status:first?'sending':'sent',id:'request',recipients:['dummy@example.com'],subject:'Previewed subject',body:'Previewed body'};},finish:async(status:string,code:string|null)=>{outcomes.push({status,code});},verify:async()=>{verifies++;},ready:async()=>true,send:async(mail:any)=>{sends++;assert.deepEqual(mail,{recipients:['dummy@example.com'],subject:'Previewed subject',body:'Previewed body'});return {accepted:['dummy@example.com'],rejected:[]};}}};}
test('only an explicitly claimed manual request sends; retries never dispatch again',async()=>{
 const f=fake();assert.equal(f.sends,0);assert.equal((await deliverManual(f.deps)).status,'sent');assert.equal((await deliverManual(f.deps)).status,'sent');assert.equal(f.sends,1);assert.equal(f.verifies,1);assert.deepEqual(f.outcomes,[{status:'sent',code:null}]);
});
test('Gmail login failure sends no message and records a safe failed result',async()=>{
 const f=fake();f.deps.verify=async()=>{throw {code:'EAUTH'};};assert.equal((await deliverManual(f.deps)).status,'failed');assert.equal(f.sends,0);assert.deepEqual(f.outcomes,[{status:'failed',code:'smtp_auth'}]);
});
test('uncertain SMTP acceptance is recorded without retrying or claiming delivery',async()=>{
 const f=fake();f.deps.send=async()=>{throw Error('Socket disconnected during DATA');};assert.equal((await deliverManual(f.deps)).status,'uncertain');assert.deepEqual(f.outcomes,[{status:'uncertain',code:'delivery_uncertain'}]);assert.equal(smtpFailure({responseCode:550},false).status,'failed');
});
test('out-of-allowlist recipients never reach SMTP',async()=>{
 const f=fake();f.deps.allowed=[];assert.equal((await deliverManual(f.deps)).status,'failed');assert.equal(f.sends,0);assert.equal(f.verifies,0);
});

test('payment changes during Gmail login cancel before any message is sent',async()=>{const f=fake();f.deps.ready=async()=>false;assert.equal((await deliverManual(f.deps)).status,'cancelled');assert.equal(f.sends,0);assert.deepEqual(f.outcomes,[{status:'cancelled',code:'batch_changed'}]);});
