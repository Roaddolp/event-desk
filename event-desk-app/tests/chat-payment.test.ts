import {test} from 'node:test';import assert from 'node:assert/strict';
import {stageChatProof,paymentChatBatches,type ChatProofSource} from '../src/chat-payment.ts';
import type {Batch} from '../src/domain.ts';
function fixture(previous:string|null=null){
 const source:ChatProofSource={attachment_id:'attachment',batch_id:'batch',batch_label:'January batch',name:'Proof.png',source_path:'thread/sender/proof.png',target_path:'batch/chat-attachment.png',copied:false,expected_version:1,previous_proof:previous};
 const copies:any[]=[];const calls:string[]=[];let loseResponse=false,failCopy=false,changeVersion=false;
 const client:any={rpc:async(name:string,args:any)=>{calls.push(name);assert.equal(args.p_batch,'batch');assert.equal(args.p_attachment,'attachment');return {data:{...source},error:null};},storage:{from:(bucket:string)=>({copy:async(from:string,to:string,options:any)=>{copies.push({bucket,from,to,options});if(!failCopy)source.copied=true;if(changeVersion)source.expected_version++;return {data:null,error:loseResponse||failCopy?Error('Copy response lost'):null};}})}};
 return {source,client,copies,calls,setLost:()=>{loseResponse=true;},setFail:()=>{failCopy=true;},setChanged:()=>{changeVersion=true;}};
}
test('chat proof stages a private copy without saving a payment or marking paid',async()=>{
 const f=fixture();const result=await stageChatProof(f.client,{id:'attachment',name:'Proof.png'},'batch',1,null,false,()=>{throw Error('No replacement expected');});
 assert.deepEqual(result,{path:'batch/chat-attachment.png',name:'Proof.png'});
 assert.deepEqual(f.copies,[{bucket:'event-desk-chat-files',from:'thread/sender/proof.png',to:'batch/chat-attachment.png',options:{destinationBucket:'event-desk-payment-proofs'}}]);
 assert(f.calls.every(name=>name==='ed_v1_chat_payment_source'));
});
test('saved or unsaved proofs require confirmation before any copy; Cancel keeps them intact',async()=>{
 for(const previous of [null,'batch/old.png']){
  const f=fixture(previous);let confirmed=0;
  const result=await stageChatProof(f.client,{id:'attachment',name:'Proof.png'},'batch',1,'batch/unsaved.png',false,message=>{confirmed++;assert.match(message,/January batch/);return false;});
  assert.equal(result,null);assert.equal(confirmed,1);assert.equal(f.copies.length,0);
 }
 const f=fixture();let confirmed=false;await stageChatProof(f.client,{id:'attachment',name:'Proof.png'},'batch',1,null,true,()=>{confirmed=true;return true;});assert(confirmed);
});
test('stale payments are rejected before copying and again after an overlapping update',async()=>{
 const f=fixture();await assert.rejects(()=>stageChatProof(f.client,{id:'attachment',name:'Proof.png'},'batch',0,null,false,()=>true),/Payment changed/);assert.equal(f.copies.length,0);
 f.setChanged();await assert.rejects(()=>stageChatProof(f.client,{id:'attachment',name:'Proof.png'},'batch',1,null,false,()=>true),/Payment changed/);
});
test('lost copy responses and repeated actions reuse the same verified proof path',async()=>{
 const f=fixture();f.setLost();const first=await stageChatProof(f.client,{id:'attachment',name:'Proof.png'},'batch',1,null,false,()=>true);
 const second=await stageChatProof(f.client,{id:'attachment',name:'Proof.png'},'batch',1,first!.path,false,()=>{throw Error('No replacement');});
 assert.deepEqual(second,first);assert.equal(f.copies.length,1);
 const failed=fixture();failed.setFail();await assert.rejects(()=>stageChatProof(failed.client,{id:'attachment',name:'Proof.png'},'batch',1,null,false,()=>true),/Copy response lost/);
});
test('assignment chat fixes its batch; General offers only the encoder’s active assignments',()=>{
 const base:Batch={id:'a',label:'A',start_date:'2034-01-01',end_date:'2034-01-05',assigned_to:'encoder'};
 const batches=[base,{...base,id:'b'},{...base,id:'archived',archived_at:'2033-01-01'},{...base,id:'deleting',deletion_started_at:'2033-01-01'},{...base,id:'other',assigned_to:'other'}];
 assert.deepEqual(paymentChatBatches(batches,'encoder').map(b=>b.id),['a','b']);assert.deepEqual(paymentChatBatches(batches,'encoder',base).map(b=>b.id),['a']);
 assert.deepEqual(paymentChatBatches(batches,'encoder',batches[2]),[]);
});
