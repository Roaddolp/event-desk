import {useRecoveredField,useClearForm,RecoveryNote} from './FormRecovery';
import {useEffect,useState} from 'react';
import type {SupabaseClient} from '@supabase/supabase-js';
import type {EventRecord} from './domain';
type Post={id:string;url:string;destination:string;published_on:string};
export function EventPublication({client,event,editable=true}:{client:SupabaseClient;event:EventRecord;editable?:boolean}){
 const [posts,setPosts]=useState<Post[]>([]),[url,setUrl]=useRecoveredField('publication:'+event.id,'url',''),[busy,setBusy]=useState(false),[ready,setReady]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const clearRecovery=useClearForm('publication:'+event.id);
 async function load(){const r=await client.from('ed_v1_publications').select('id,url,destination,published_on').eq('event_id',event.id).order('published_on',{ascending:false});if(r.error)throw r.error;setPosts(r.data as Post[]);setReady(true);}
 useEffect(()=>{void load().catch(x=>setError(x.message));},[client,event.id]);
 async function save(e:React.FormEvent){e.preventDefault();if(busy)return;setBusy(true);setError('');setNotice('');try{const r=await client.rpc('ed_v1_record_post_link',{p_event:event.id,p_url:url});if(r.error)throw r.error;await load();setUrl('');clearRecovery();setNotice('Post link saved.');}catch(x){setError((x as Error).message);}finally{setBusy(false);}}
 return <section className="reviewpanel"><h3>Facebook publication</h3><p>{ready?(posts.length?'Published — '+posts.length+' recorded post link(s)':'No publication recorded yet.'):'Loading publishing records…'}</p>{editable&&<form onSubmit={e=>void save(e)}><RecoveryNote/><fieldset disabled={busy||!ready}><label>Facebook post URL<input required type="url" placeholder="https://www.facebook.com/…/posts/…" value={url} onChange={e=>setUrl(e.target.value)}/></label><button type="submit" className="primary">{busy?'Saving…':'Save Facebook post link'}</button></fieldset></form>}{posts.length>0&&<details><summary>Saved post links ({posts.length})</summary>{posts.map(p=><p key={p.id}><a href={p.url} target="_blank" rel="noopener noreferrer">{p.url}</a></p>)}</details>}{notice&&<p role="status" className="success">{notice}</p>}{error&&<p role="alert" className="error">{error}</p>}</section>;
}
