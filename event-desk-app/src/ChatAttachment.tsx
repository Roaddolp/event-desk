import {useEffect,useRef,useState} from 'react';
import type {SupabaseClient} from '@supabase/supabase-js';
import {CHAT_BUCKET,type Attachment} from './chat-files';
export function ChatAttachment({client,file}:{client:SupabaseClient;file:Attachment}){
 const [url,setUrl]=useState(''),[error,setError]=useState(''),[previewFailed,setPreviewFailed]=useState(false),[busy,setBusy]=useState(false),alive=useRef(true);
 useEffect(()=>{alive.current=true;return()=>{alive.current=false;};},[]);
 async function open(){if(busy)return;setBusy(true);setError('');setUrl('');setPreviewFailed(false);try{const r=await client.storage.from(CHAT_BUCKET).createSignedUrl(file.path,60);if(r.error)throw r.error;if(alive.current)setUrl(r.data.signedUrl);}catch(x){if(alive.current)setError('Could not open attachment. '+(x as Error).message);}finally{if(alive.current)setBusy(false);}}
 return <section className="chat-attachment"><strong>{file.name}</strong><small>{file.mime==='application/pdf'?'PDF':'Image'} · {(file.bytes/1024).toFixed(0)} KB</small><button type="button" disabled={busy} onClick={()=>void open()}>{busy?'Opening…':url?'Refresh private link':'View attachment'}</button>{url&&<>{file.mime.startsWith('image/')&&!previewFailed&&<img src={url} alt={file.name} onLoad={()=>window.dispatchEvent(new Event('resize'))} onError={()=>{setPreviewFailed(true);setError('Preview could not load. Use Open / save file, or refresh the private link.');}}/>}<a href={url} target="_blank" rel="noopener noreferrer">Open / save file</a><small>Private link expires in 60 seconds.</small></>}{error&&<p role="alert">{error}</p>}</section>;
}
