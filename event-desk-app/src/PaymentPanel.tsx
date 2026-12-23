import {PaymentFollowup} from './PaymentFollowup';
import {paymentStatus} from './payment-status';
import {useRecoveredField,useClearForm,RecoveryNote} from './FormRecovery';
import {useEffect,useRef,useState} from 'react';
import type {SupabaseClient} from '@supabase/supabase-js';
import type {Batch,Role} from './domain';
import {PAYMENT_BUCKET,stageChatProof,type ChatProofChoice} from './chat-payment';
import './assignment.css';
import './payment.css';
type Payment={amount:number;currency:string;received_on:string|null;proof_path:string|null;paid:boolean;version:number;updated_at:string};
export function PaymentPanel({client,batch,role}:{client:SupabaseClient;batch:Batch;role:Role}){
 const form='payment:'+batch.id;
 const [record,setRecord]=useState<Payment|null>(null);
 const [amount,setAmount,hydrateAmount]=useRecoveredField(form,'amount',''),[date,setDate,hydrateDate]=useRecoveredField(form,'date','');
 const [path,setPath,hydratePath]=useRecoveredField<string|null>(form,'path',null),[expected,setExpected,hydrateExpected]=useRecoveredField(form,'expected',0);
 const [chatSource,setChatSource]=useRecoveredField<ChatProofChoice|null>(form,'chatSource',null),[proofName,setProofName]=useRecoveredField(form,'proofName','');
 const [file,setFile]=useState<File|null>(null),[busy,setBusy]=useState(false),[loaded,setLoaded]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState(''),[proofUrl,setProofUrl]=useState('');
 const input=useRef<HTMLInputElement>(null),alive=useRef(true),lock=useRef(false),clearRecovery=useClearForm(form);
 const canEdit=role==='encoder'&&!batch.archived_at&&!batch.deletion_started_at;
 async function fetchPayment(){const r=await client.from('ed_v1_payments').select('*').eq('batch_id',batch.id).maybeSingle();if(r.error)throw r.error;return r.data as Payment|null;}
 useEffect(()=>{alive.current=true;void fetchPayment().then(p=>{if(!alive.current)return;setRecord(p);hydrateExpected(p?.version??0);hydrateAmount(p?String(p.amount):'');hydrateDate(p?.received_on??'');hydratePath(p?.proof_path??null);setLoaded(true);}).catch(x=>{if(alive.current)setError(x.message);});return()=>{alive.current=false;};},[client,batch.id]);
 async function reloadSaved(){
  if(lock.current||!canEdit||!confirm('Reload the saved payment? Unsaved amount, date and proof selections will be replaced. The chat attachment choice will remain available.'))return;
  lock.current=true;setBusy(true);setError('');
  try{const p=await fetchPayment();if(!alive.current)return;setRecord(p);setExpected(p?.version??0);setAmount(p?String(p.amount):'');setDate(p?.received_on??'');setPath(p?.proof_path??null);setProofName('');setFile(null);setProofUrl('');if(input.current)input.current.value='';setLoaded(true);setNotice('Saved payment reloaded. Review these details before making changes.');}
  catch(x){if(alive.current)setError((x as Error).message);}finally{lock.current=false;if(alive.current)setBusy(false);}
 }
 async function attachFromChat(){
  if(lock.current||!loaded||!canEdit||!chatSource)return;lock.current=true;setBusy(true);setError('');setNotice('');
  try{const selected=await stageChatProof(client,chatSource,batch.id,expected,path,!!file,message=>confirm(message));if(!selected||!alive.current)return;
   setExpected(expected);setPath(selected.path);setProofName(selected.name);setChatSource(null);setFile(null);setProofUrl('');if(input.current)input.current.value='';
   setNotice('Chat proof selected. Review the amount and date received, then Save payment details or confirm Mark as paid.');
  }catch(x){if(alive.current)setError((x as Error).message+' Your payment inputs have been kept.');}finally{lock.current=false;if(alive.current)setBusy(false);}
 }
 async function save(paid:boolean){
  if(lock.current||!loaded||!canEdit)return;lock.current=true;setBusy(true);setError('');setNotice('');let proof=path;
  try{
   if(file){if(!['image/jpeg','image/png','application/pdf'].includes(file.type)||file.size>5242880||file.size===0)throw Error('Use a nonempty JPG, PNG or PDF, up to 5 MB.');
    const ext=file.type==='application/pdf'?'pdf':file.type==='image/png'?'png':'jpg';proof=`${batch.id}/${crypto.randomUUID()}.${ext}`;
    const r=await client.storage.from(PAYMENT_BUCKET).upload(proof,file,{upsert:false,contentType:file.type});if(r.error)throw r.error;if(!alive.current)return;
    setPath(proof);setFile(null);setProofName('');if(input.current)input.current.value='';
   }
   const r=await client.rpc('ed_v1_save_payment',{p_batch:batch.id,p_expected:expected,p_amount:Number(amount),p_currency:'PHP',p_received:date||null,p_proof:proof,p_paid:paid});if(r.error)throw r.error;if(!alive.current)return;
   const p=await fetchPayment();if(!alive.current)return;if(!p)throw Error('The saved payment could not be loaded.');setRecord(p);setExpected(p.version);setChatSource(null);clearRecovery();
   setNotice(paid?'Server confirmed: payment marked paid.':'Server confirmed: payment details saved.');
  }catch(x){if(alive.current)setError((x as Error).message+' Your input is retained. Use Reload saved payment if the record changed.');}finally{lock.current=false;if(alive.current)setBusy(false);}
 }
 async function view(proof:string){setError('');setProofUrl('');const r=await client.storage.from(PAYMENT_BUCKET).createSignedUrl(proof,60);if(!alive.current)return;if(r.error)setError(r.error.message);else setProofUrl(r.data.signedUrl);}
 return <section className="assignment-panel payment-panel"><h2>Payment summary</h2>
  <div className="payment-summary-grid"><div><span>Status</span><strong>{paymentStatus(!!batch.submitted_at,!!record?.paid,!!record)}</strong></div><div><span>Amount · PHP</span><strong>{record?new Intl.NumberFormat('en-PH',{style:'currency',currency:'PHP'}).format(Number(record.amount)):'—'}</strong></div><div><span>Date received</span><strong>{record?.received_on?record.received_on.split('-').reverse().join('/'):'—'}</strong></div></div>
  {batch.submitted_at&&<p>Submitted: {new Date(batch.submitted_at).toLocaleString('en-GB',{timeZone:'Asia/Manila'})} PHT</p>}
  {record?.proof_path&&<button disabled={busy} onClick={()=>void view(record.proof_path!)}>View saved proof</button>}
  {proofUrl&&<p><a href={proofUrl} target="_blank" rel="noopener noreferrer">Open private proof (link expires in 60 seconds)</a></p>}
  {canEdit?<form onSubmit={e=>{e.preventDefault();void save(record?.paid??false);}}><h3>Payment details</h3><RecoveryNote/>
   <button type="button" disabled={busy} onClick={()=>void reloadSaved()}>Reload saved payment</button>
   {chatSource&&<div className="payment-chat-source"><h4>Proof from chat</h4><p>{chatSource.name}</p><p>For <b>{batch.label}</b>. Selecting this file does not save or mark the payment as paid.</p><button type="button" disabled={busy||!loaded} onClick={()=>void attachFromChat()}>{busy?'Preparing…':'Attach to payment form'}</button><button type="button" disabled={busy} onClick={()=>setChatSource(null)}>Cancel</button></div>}
   <fieldset disabled={busy||!loaded}><div><label>Amount (₱ PHP)<input type="number" required min="0.01" step="0.01" value={amount} onChange={e=>{setExpected(expected);setAmount(e.target.value);}}/></label><p className="currency-note">Philippine peso (PHP)</p></div>
    <label>Date received<input type="date" value={date} onChange={e=>{setExpected(expected);setDate(e.target.value);}}/></label>
    <label>Payment proof (JPG, PNG or PDF · maximum 5 MB)<input ref={input} type="file" accept="image/jpeg,image/png,application/pdf" onChange={e=>{setExpected(expected);setFile(e.target.files?.[0]??null);setProofName('');setError('');}}/></label>
    <p className="proof-help">{file?`Selected: ${file.name}`:path?(record?.proof_path===path?'Saved proof is attached. Select a file only to replace it.':proofName?`Selected from chat: ${proofName}. Save the form to confirm.`:'Proof uploaded. Save details to attach it to this payment.'):'No proof selected.'}</p>
    {path&&path!==record?.proof_path&&<button type="button" onClick={()=>void view(path)}>View selected proof</button>}
    <div className="payment-actions"><button type="submit">{busy?'Saving…':'Save payment details'}</button>{!record?.paid&&<button type="button" className="primary" disabled={!amount||!date||(!file&&!path)} onClick={()=>{if(confirm('Confirm you received this payment and mark it paid?'))void save(true);}}>Mark as paid</button>}</div>
   </fieldset></form>:<p className="payment-readonly">Read-only payment record. Only the assigned encoder can update payments in active assignments.</p>}
  {loaded&&<PaymentFollowup key={batch.id+String(record?.paid)} client={client} batch={batch} role={role} paid={!!record?.paid}/> }
  {error&&<p className="error" role="alert">{error}</p>}{notice&&<p className="success" role="status">{notice}</p>}
 </section>;
}
