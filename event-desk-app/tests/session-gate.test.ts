import {test} from 'node:test';
import assert from 'node:assert/strict';
import {SessionGate} from '../src/session-gate.ts';
test('same-account tab focus and token renewal never reload or clear either workspace',()=>{
 for(const user of ['encoder','supervisor']){
  const gate=new SessionGate();assert.equal(gate.update('INITIAL_SESSION',user),'load');
  for(const event of ['SIGNED_IN','TOKEN_REFRESHED','SIGNED_IN','USER_UPDATED'])assert.equal(gate.update(event,user),'ignore');
  assert(gate.accepts(user));
 }
});
test('account switch and sign-out invalidate prior-account results even during overlapping requests',()=>{
 const gate=new SessionGate();gate.update('SIGNED_IN','encoder');
 assert.equal(gate.update('SIGNED_IN','supervisor'),'load');
 assert(!gate.accepts('encoder'));assert(gate.accepts('supervisor'));
 assert.equal(gate.update('SIGNED_OUT',null),'clear');assert(!gate.accepts('supervisor'));
 assert.equal(gate.update('SIGNED_OUT',null),'ignore');
 assert.equal(gate.update('SIGNED_IN','supervisor'),'load');
});
test('initial signed-out state clears demo data without repeated reloads',()=>{
 const gate=new SessionGate();assert.equal(gate.update('INITIAL_SESSION',null),'clear');
 assert.equal(gate.update('INITIAL_SESSION',null),'ignore');assert(!gate.accepts('encoder'));
});
