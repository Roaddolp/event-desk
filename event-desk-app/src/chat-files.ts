import type {SupabaseClient} from '@supabase/supabase-js';
export const CHAT_BUCKET='event-desk-chat-files';
export type Attachment={id:string;path:string;name:string;mime:string;bytes:number;uploaded?:boolean};
export function validateChatFile(file:{name:string;type:string;size:number}){
 if(!['image/jpeg','image/png','application/pdf'].includes(file.type)||file.size<=0||file.size>5242880)throw Error('Use a nonempty JPG, PNG or PDF, up to 5 MB.');
 if(!file.name.trim()||file.name.length>180||/[\x00-\x1f\x7f/\\]/.test(file.name))throw Error('Use a file name up to 180 characters without slashes.');
}
export function matchesFileHeader(mime:string,header:Uint8Array){
 const signature=mime==='image/png'?[137,80,78,71,13,10,26,10]:mime==='image/jpeg'?[255,216,255]:mime==='application/pdf'?[37,80,68,70,45]:[];
 return signature.length>0&&signature.every((byte,i)=>header[i]===byte);
}
export async function uploadChatFile(client:SupabaseClient,thread:string,file:File,onReserved:(a:Attachment)=>void){
 validateChatFile(file);
 if(!matchesFileHeader(file.type,new Uint8Array(await file.slice(0,8).arrayBuffer())))throw Error('This file does not match its JPG, PNG or PDF type.');
 const id=crypto.randomUUID();
 const reserve=await client.rpc('ed_v1_chat_reserve_file',{p_thread:thread,p_id:id,p_name:file.name,p_mime:file.type,p_bytes:file.size});
 if(reserve.error)throw reserve.error;
 const attachment:Attachment={id,path:reserve.data,name:file.name.trim(),mime:file.type,bytes:file.size,uploaded:false};
 onReserved(attachment);
 const result=await client.storage.from(CHAT_BUCKET).upload(attachment.path,file,{upsert:false,contentType:file.type});
 if(result.error){
  // An upload can succeed even when its response is lost. Verify before asking for a retry.
  const status=await client.rpc('ed_v1_chat_file_status',{p_id:id});
  if(status.error||!status.data?.uploaded)throw result.error;
 }
 return {...attachment,uploaded:true};
}
export function enterSends(key:string,shift:boolean,composing:boolean,repeat:boolean,modified=false){return key==='Enter'&&!shift&&!composing&&!repeat&&!modified;}
