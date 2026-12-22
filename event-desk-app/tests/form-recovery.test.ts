import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readRecovery,writeRecovery,recoveryKey,clearUserRecovery,removeRecovery} from '../src/form-recovery-store.ts';
function storage(){const values:Record<string,string>={};return new Proxy(values,{get(target,key){if(key==='getItem')return (k:string)=>target[k]??null;if(key==='setItem')return (k:string,v:string)=>{target[k]=v;};if(key==='removeItem')return (k:string)=>{delete target[k];};return target[key as string];}}) as unknown as Storage;}
test('typed values survive new reads and stay isolated by account, project and form',()=>{
 const s=storage(),key=recoveryKey('encoder','project-a','event:1');
 const input={title:'Unsaved title',description:'Unfinished details',categories:['Family']};
 assert(writeRecovery(s,key,input));assert.deepEqual(readRecovery(s,key),input);
 for(const other of [recoveryKey('supervisor','project-a','event:1'),recoveryKey('encoder','project-b','event:1'),recoveryKey('encoder','project-a','event:2')])assert.equal(readRecovery(s,other),null);
 removeRecovery(s,key);assert.equal(readRecovery(s,key),null);
});
test('sign-out cleanup removes only the previous account’s drafts',()=>{
 const s=storage(),a=recoveryKey('encoder','project-a','payment'),b=recoveryKey('supervisor','project-a','feedback');
 writeRecovery(s,a,{amount:'300'});writeRecovery(s,b,{feedback:'Clarify venue'});clearUserRecovery(s,'encoder');
 assert.equal(readRecovery(s,a),null);assert.deepEqual(readRecovery(s,b),{feedback:'Clarify venue'});
});
test('corrupt or blocked storage fails safely without affecting database work',()=>{
 const s=storage();s.setItem('bad','invalid JSON');assert.equal(readRecovery(s,'bad'),null);
 const blocked={getItem(){throw Error('blocked');},setItem(){throw Error('full');}} as unknown as Storage;
 assert.equal(readRecovery(blocked,'key'),null);assert.equal(writeRecovery(blocked,'key',{}),false);
});
