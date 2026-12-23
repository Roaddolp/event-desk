import {test} from 'node:test';import assert from 'node:assert/strict';
import {validateChatFile,matchesFileHeader,enterSends,uploadChatFile} from '../src/chat-files.ts';
test('chat files accept only nonempty JPG, PNG and PDF up to 5 MB',()=>{
 for(const type of ['image/jpeg','image/png','application/pdf'])assert.doesNotThrow(()=>validateChatFile({name:'Proof',type,size:5242880}));
 for(const size of [0,5242881])assert.throws(()=>validateChatFile({name:'Proof.png',type:'image/png',size}));
 assert.throws(()=>validateChatFile({name:'Proof.svg',type:'image/svg+xml',size:100}));
 assert.throws(()=>validateChatFile({name:'../proof.png',type:'image/png',size:100}));
 assert(matchesFileHeader('image/png',new Uint8Array([137,80,78,71,13,10,26,10])));
 assert(matchesFileHeader('image/jpeg',new Uint8Array([255,216,255])));
 assert(matchesFileHeader('application/pdf',new Uint8Array([37,80,68,70,45])));
 assert(!matchesFileHeader('image/png',new Uint8Array([37,80,68,70,45])));
});
test('Enter sends once, Shift+Enter and IME composition never send',()=>{
 assert(enterSends('Enter',false,false,false));
 assert(!enterSends('Enter',true,false,false));assert(!enterSends('Enter',false,true,false));
 assert(!enterSends('Enter',false,false,true));assert(!enterSends('Enter',false,false,false,true));assert(!enterSends('a',false,false,false));
});
test('lost upload response is verified without uploading another copy',async()=>{
 let uploads=0;const reserved:any[]=[];
 const client:any={rpc:async(name:string)=>name==='ed_v1_chat_reserve_file'?{data:'thread/sender/file.png',error:null}:{data:{uploaded:true},error:null},storage:{from:()=>({upload:async()=>{uploads++;return {error:Error('Response lost')};}})}};
 const file=new File([new Uint8Array([137,80,78,71,13,10,26,10])],'Proof.png',{type:'image/png'});
 const result=await uploadChatFile(client,'thread',file,a=>reserved.push(a));
 assert.equal(uploads,1);assert.equal(reserved.length,1);assert.equal(reserved[0].uploaded,false);assert.equal(result.uploaded,true);assert.equal(result.id,reserved[0].id);
});
test('failed upload retains the reserved path and does not claim a successful upload',async()=>{
 let reserved:any;const client:any={rpc:async(name:string)=>name==='ed_v1_chat_reserve_file'?{data:'thread/sender/file.pdf',error:null}:{data:{uploaded:false},error:null},storage:{from:()=>({upload:async()=>({error:Error('Offline')})})}};
 const file=new File(['%PDF-dummy'],'Proof.pdf',{type:'application/pdf'});
 await assert.rejects(()=>uploadChatFile(client,'thread',file,a=>{reserved=a;}),/Offline/);
 assert.equal(reserved.path,'thread/sender/file.pdf');assert.equal(reserved.uploaded,false);
});
