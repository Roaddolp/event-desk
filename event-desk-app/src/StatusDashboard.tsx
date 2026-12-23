import {paymentStatus} from './payment-status';
import {EncoderDashboard} from './EncoderDashboard';
import {SupervisorDashboard} from './SupervisorDashboard';
import {useEffect,useState} from 'react';
import type {SupabaseClient} from '@supabase/supabase-js';
import {CITIES,missing,type EventFilter,type Batch,type EventRecord,type Role} from './domain';
import './dashboard.css';
type Progress={city:string;saved:number;complete:number;submitted:number;approved:number;changes:number;pending:number};
export function StatusDashboard({client,batch,events,published,role,onEvents,onPayments}:{client:SupabaseClient|null;batch:Batch;events:EventRecord[];published:string[];role:Role;onEvents:(city?:string,filter?:EventFilter)=>void;onPayments:()=>void}){
 const [rows,setRows]=useState<Progress[]|null>(null),[payment,setPayment]=useState<string>('Loading…'),[error,setError]=useState('');
 useEffect(()=>{let active=true;if(!client){setRows(CITIES.map(city=>{const list=events.filter(e=>e.city===city);return {city,saved:list.length,complete:list.filter(e=>!missing(e).length).length,submitted:list.filter(e=>e.status==='submitted').length,approved:list.filter(e=>e.review_state==='approved').length,changes:list.filter(e=>e.review_state==='changes_requested').length,pending:list.filter(e=>e.status==='submitted'&&(e.review_state??'pending')==='pending').length};}));setPayment('Demo — no payment');return;}void Promise.all([client.rpc('ed_v1_batch_progress',{p_batch:batch.id}),client.from('ed_v1_payments').select('paid').eq('batch_id',batch.id).maybeSingle()]).then(([r,p])=>{if(!active)return;if(r.error||p.error){setError(r.error?.message??p.error?.message??'Unable to load summary');return;}setRows(r.data as Progress[]);setPayment(paymentStatus(!!batch.submitted_at,!!p.data?.paid,!!p.data));});return()=>{active=false;};},[client,batch.id,batch.submitted_at,events]);
 if(error)return <p className="error" role="alert">{error}</p>;if(!rows)return <p>Loading assignment progress…</p>;
 if(role==='supervisor')return <SupervisorDashboard client={client} batch={batch} rows={rows} events={events} published={published} payment={payment} onEvents={onEvents} onPayments={onPayments}/>;
 return <EncoderDashboard client={client} batch={batch} rows={rows} events={events} payment={payment} onEvents={onEvents} onPayments={onPayments}/>;
}
