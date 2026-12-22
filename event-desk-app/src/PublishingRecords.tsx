import {useEffect,useState} from 'react';
import type {SupabaseClient} from '@supabase/supabase-js';
import {CITIES,type EventRecord,type Role} from './domain';
import {FacebookLinks} from './FacebookLinks';
type Post={id:string;event_id:string;url:string;destination:string;published_on:string};
export function PublishingRecords({client,events,role}:{client:SupabaseClient;events:EventRecord[];role:Role}){
 const [posts,setPosts]=useState<Post[]>([]),[city,setCity]=useState('Melbourne'),[error,setError]=useState('');
 async function load(){const r=await client.from('ed_v1_publications').select('*').order('published_on',{ascending:false});if(r.error)throw r.error;setPosts(r.data as Post[]);}
 useEffect(()=>{void load().catch(x=>setError(x.message));},[client]);
 return <><section className="assignment-panel"><h2>Publishing records</h2><p>Publication documentation for the selected weekly batch. Supervisors add post links inside approved event details in Submitted events. Recorded links do not independently verify Facebook publication.</p><label>City<select value={city} onChange={e=>{setCity(e.target.value);}}>{CITIES.map(c=><option key={c}>{c}</option>)}</select></label>{events.filter(e=>e.city===city).map(e=>{const list=posts.filter(p=>p.event_id===e.id);return <article key={e.id} style={{padding:'20px 0',borderBottom:'1px solid #ddd'}}><h3>{e.title||'Untitled draft'}</h3><p>{e.review_state!=='approved'?'Not ready — approval required':list.length?'Published':'Approved — not yet published'}</p>{list.length>0&&<details><summary>View records ({list.length})</summary>{list.map(p=><p key={p.id}>{p.destination} · {p.published_on}<br/><a href={p.url} target="_blank" rel="noopener noreferrer">{p.url}</a></p>)}</details>}</article>})}{!events.some(e=>e.city===city)&&<p>No visible events for this city yet.</p>}{error&&<p role="alert" className="error">{error}</p>}</section><details><summary>Legacy page links (not assigned to events)</summary><FacebookLinks client={client} role={role}/></details></>;
}
