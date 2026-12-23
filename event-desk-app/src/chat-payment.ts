import type {SupabaseClient} from '@supabase/supabase-js';
import type {Batch} from './domain';
import {CHAT_BUCKET} from './chat-files.ts';
export const PAYMENT_BUCKET='event-desk-payment-proofs';
export type ChatProofChoice={id:string;name:string};
export type ChatProofSource={attachment_id:string;batch_id:string;batch_label:string;name:string;source_path:string;target_path:string;copied:boolean;expected_version:number;previous_proof:string|null};
export function paymentChatBatches(batches:Batch[],userId:string,batch?:Batch){return batches.filter(b=>b.assigned_to===userId&&!b.archived_at&&!b.deletion_started_at&&(!batch||b.id===batch.id));}
export async function chatProofSource(client:SupabaseClient,id:string,batch:string){
 const r=await client.rpc('ed_v1_chat_payment_source',{p_attachment:id,p_batch:batch});if(r.error)throw r.error;
 const source=r.data as ChatProofSource;
 if(!source||source.attachment_id!==id||source.batch_id!==batch)throw Error('The attachment does not match the selected payment batch.');
 return source;
}
export async function stageChatProof(client:SupabaseClient,choice:ChatProofChoice,batch:string,expected:number,currentPath:string|null,hasFile:boolean,confirmReplace:(message:string)=>boolean){
 const source=await chatProofSource(client,choice.id,batch);
 const checkVersion=(s:ChatProofSource)=>{if(s.expected_version!==expected)throw Error('Payment changed. Use Reload saved payment to review the latest details before attaching this proof.');};
 checkVersion(source);
 if(hasFile||(currentPath&&currentPath!==source.target_path)||(source.previous_proof&&source.previous_proof!==source.target_path)){
  if(!confirmReplace(`Replace the selected or saved payment proof for ${source.batch_label} with ${source.name}? The saved record changes only after you save the payment form.`))return null;
 }
 if(!source.copied){
  const result=await client.storage.from(CHAT_BUCKET).copy(source.source_path,source.target_path,{destinationBucket:PAYMENT_BUCKET});
  // Confirm persisted metadata even if the copy response was lost or duplicated.
  const verified=await chatProofSource(client,choice.id,batch);checkVersion(verified);
  if(!verified.copied)throw result.error??Error('The proof copy could not be confirmed. Your payment details have been kept. Retry attaching this proof.');
 }
 return {path:source.target_path,name:source.name};
}
