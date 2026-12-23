import {createClient} from 'npm:@supabase/supabase-js@2.120.1';
import nodemailer from 'npm:nodemailer@10.6.10';
import {deliverManual,dummyAllowlist} from './delivery.ts';
const origin='https://event-desk-appv1.pages.dev';
const cors={'Access-Control-Allow-Origin':origin,'Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type','Access-Control-Allow-Methods':'POST, OPTIONS','Cache-Control':'no-store','Vary':'Origin'};
const json=(value:unknown,status=200)=>Response.json(value,{status,headers:cors});
Deno.serve(async(req:Request)=>{
 if(req.headers.get('origin')&&req.headers.get('origin')!==origin)return json({message:'Origin not allowed'},403);
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers:cors});
 if(req.method!=='POST')return json({message:'POST required'},405);
 const authorization=req.headers.get('authorization')??'';
 if(!authorization.startsWith('Bearer '))return json({message:'Sign in to your workspace.'},401);
 try{
  const url=Deno.env.get('SUPABASE_URL')!,anon=Deno.env.get('SUPABASE_ANON_KEY')!,secret=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
  const user=createClient(url,anon,{global:{headers:{Authorization:authorization}},auth:{persistSession:false,autoRefreshToken:false}});
  const auth=await user.auth.getUser(authorization.slice(7));if(auth.error||!auth.data.user)return json({message:'Sign in to your workspace.'},401);
  const payload=await req.json();const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  if(!['preview','send'].includes(payload.action)||!uuid.test(payload.request_id??'')||(payload.action==='preview'&&!uuid.test(payload.batch_id??'')))return json({message:'Invalid follow-up request.'},400);
  const sender=(Deno.env.get('GMAIL_SENDER')??'').trim().toLowerCase(),password=(Deno.env.get('GMAIL_APP_PASSWORD')??'').replace(/\s/g,'');
  let allowed:string[];
  try{allowed=dummyAllowlist(Deno.env.get('PAYMENT_TEST_RECIPIENTS')??'');if(Deno.env.get('PAYMENT_EMAIL_MODE')!=='dummy'||!/^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@(?:gmail|googlemail)\.com$/.test(sender)||!/^[a-z]{16}$/i.test(password))throw Error();}catch{return json({message:'Dummy email setup is incomplete. No email was sent.'},503);}
  if(!allowed.includes((auth.data.user.email??'').toLowerCase()))return json({message:'Dummy accounts only: this account is not allowlisted.'},403);
  const admin=createClient(url,secret,{auth:{persistSession:false,autoRefreshToken:false}});
  const configured=await admin.rpc('ed_v1_followup_configure',{p_allowed:allowed});if(configured.error)return json({message:'Email configuration could not be checked. No email was sent.'},503);
  if(payload.action==='preview'){
   const r=await user.rpc('ed_v1_followup_prepare',{p_batch:payload.batch_id,p_request:payload.request_id});
   if(r.error)return json({message:r.error.message},409);
   return json({...r.data,sender});
  }
  const transport=nodemailer.createTransport({host:'smtp.gmail.com',port:465,secure:true,auth:{user:sender,pass:password},connectionTimeout:10000,greetingTimeout:10000,socketTimeout:15000,tls:{rejectUnauthorized:true,minVersion:'TLSv1.2'},logger:false,debug:false});
  try{
   const result=await deliverManual({allowed,
    claim:async()=>{const r=await admin.rpc('ed_v1_followup_claim',{p_id:payload.request_id,p_actor:auth.data.user.id});if(r.error)throw Error(r.error.message);return r.data;},
    finish:async(status,code)=>{const r=await admin.rpc('ed_v1_followup_finish',{p_id:payload.request_id,p_status:status,p_code:code});if(r.error)throw Error('Delivery history could not be confirmed.');},
    verify:()=>transport.verify(),
    ready:async()=>{const r=await admin.rpc('ed_v1_followup_ready',{p_id:payload.request_id});return !r.error&&r.data===true;},
    send:async(mail)=>{const info=await transport.sendMail({from:{name:'Event Desk dummy test',address:sender},to:mail.recipients,subject:mail.subject,text:mail.body,messageId:`<event-desk-${payload.request_id}@gmail.com>`,disableFileAccess:true,disableUrlAccess:true});return {accepted:info.accepted??[],rejected:info.rejected??[]};}
   });return json(result);
  }catch(error){return json({message:(error as Error).message},409);}finally{transport.close();}
 }catch{return json({message:'Follow-up could not be completed. Check its history before trying again.'},500);}
});
