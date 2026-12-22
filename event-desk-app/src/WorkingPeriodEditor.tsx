import {useRecoveredField,useClearForm,RecoveryNote} from './FormRecovery';
import {useState} from 'react';
import type {SupabaseClient} from '@supabase/supabase-js';
import type {Batch} from './domain';
export function WorkingPeriodEditor({client,batch,onSaved,onClose}:{client:SupabaseClient;batch:Batch;onSaved:()=>Promise<void>;onClose:()=>void}){
 const [start,setStart]=useRecoveredField('working:'+batch.id,'start',batch.working_start_date??''),[end,setEnd]=useRecoveredField('working:'+batch.id,'end',batch.working_end_date??''),[busy,setBusy]=useState(false),[error,setError]=useState('');
 const clearRecovery=useClearForm('working:'+batch.id);
 const [expected,setExpected]=useRecoveredField('working:'+batch.id,'expected',JSON.stringify([batch.working_start_date??null,batch.working_end_date??null]));
 async function save(e:React.FormEvent){e.preventDefault();if(busy)return;setError('');if(!!start!==!!end||(start&&end<start)){setError('Enter both working dates in order, or leave both empty.');return;}setBusy(true);try{const r=await client.rpc('ed_v1_set_working_period',{p_batch:batch.id,p_start:start||null,p_end:end||null,p_expected_start:JSON.parse(expected)[0],p_expected_end:JSON.parse(expected)[1]});if(r.error)throw r.error;clearRecovery();await onSaved();onClose();}catch(x){setError((x as Error).message);}finally{setBusy(false);}}
 return <form onSubmit={e=>void save(e)} className="working-period-editor"><h3>Working period · {batch.label}</h3><p>When the encoder will work on this batch. Event coverage stays unchanged. Leave both empty if scheduling is not yet decided.</p><RecoveryNote/><fieldset disabled={busy}><div className="twocol"><label>Work starts<input type="date" value={start} onChange={e=>(()=>{setExpected(expected);setStart(e.target.value);})()}/></label><label>Work ends<input type="date" min={start} value={end} onChange={e=>(()=>{setExpected(expected);setEnd(e.target.value);})()}/></label></div><div><button type="submit" className="primary">{busy?'Saving…':'Save working period'}</button> <button type="button" onClick={onClose}>Cancel</button></div></fieldset>{error&&<p className="error" role="alert">{error}</p>}</form>;
}
