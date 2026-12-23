export function dummyAllowlist(value:string){
 const addresses=[...new Set(value.split(/[\s,;]+/).filter(Boolean).map(e=>e.toLowerCase()))];
 if(!addresses.length||addresses.length>10||addresses.some(e=>!(/^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-z0-9.-]+\.[a-z]{2,}$/.test(e))))throw Error('Dummy email settings are not configured.');
 return addresses;
}
export function smtpFailure(error:unknown,beforeMessage:boolean){
 const e=error as {code?:string;responseCode?:number;command?:string};
 if(beforeMessage||['CONN','AUTH','EHLO','HELO','MAIL FROM','RCPT TO'].includes(e.command??'')||Number(e.responseCode)>=400){
  return {status:'failed',code:e.code==='EAUTH'?'smtp_auth':Number(e.responseCode)>=400?'smtp_rejected':'smtp_connection'};
 }
 return {status:'uncertain',code:'delivery_uncertain'};
}
type Claimed={dispatch:boolean;status:string;id:string;recipients?:string[];subject?:string;body?:string};
type Dependencies={claim:()=>Promise<Claimed>;finish:(status:string,code:string|null)=>Promise<void>;verify:()=>Promise<unknown>;ready:()=>Promise<boolean>;send:(mail:{recipients:string[];subject:string;body:string})=>Promise<{accepted:unknown[];rejected?:unknown[]}>;allowed:string[]};
export async function deliverManual(deps:Dependencies){
 const job=await deps.claim();if(!job.dispatch)return {id:job.id,status:job.status};
 if(!job.recipients?.length||job.recipients.some(e=>!deps.allowed.includes(e))){await deps.finish('failed','smtp_rejected');return {id:job.id,status:'failed'};}
 let beforeMessage=true;
 try{
  await deps.verify();
  if(!await deps.ready()){await deps.finish('cancelled','batch_changed');return {id:job.id,status:'cancelled'};}
  beforeMessage=false;
  const sent=await deps.send({recipients:job.recipients,subject:job.subject!,body:job.body!});
  const accepted=sent.accepted.map(e=>String(e).toLowerCase());
  const all=job.recipients.every(e=>accepted.includes(e))&&!(sent.rejected?.length);
  await deps.finish(all?'sent':'uncertain',all?null:'partial_acceptance');
  return {id:job.id,status:all?'sent':'uncertain'};
 }catch(error){
  const outcome=smtpFailure(error,beforeMessage);
  // A delivery result that could not be recorded must never trigger another send.
  try{await deps.finish(outcome.status,outcome.code);}catch{return {id:job.id,status:'uncertain'};}
  return {id:job.id,status:outcome.status};
 }
}
