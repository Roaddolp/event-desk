import {createContext,useContext,useEffect,useState} from 'react';
import type {ReactNode} from 'react';
import type {SupabaseClient} from '@supabase/supabase-js';
export type Inbox={change_version:number;thread_id:string;last_message_id:number;unread_count:number};
const ChatContext=createContext({inbox:[] as Inbox[],connected:false,refresh:()=>{}});
export const useChatUpdates=()=>useContext(ChatContext);
export function ChatUpdates({client,userId,children}:{client:SupabaseClient|null;userId:string;children:ReactNode}){
 const [inbox,setInbox]=useState<Inbox[]>([]),[connected,setConnected]=useState(false);
 useEffect(()=>{if(!client||!userId)return;let active=true,sequence=0,timer:ReturnType<typeof setTimeout>|undefined;async function load(){const ticket=++sequence;const r=await client!.from('ed_v1_chat_inbox').select('thread_id,last_message_id,unread_count,change_version').eq('recipient_id',userId);if(active&&ticket===sequence&&!r.error){setInbox(r.data as Inbox[]);window.dispatchEvent(new Event('event-desk-chat-updated'));}}
 const refresh=()=>{clearTimeout(timer);timer=setTimeout(()=>void load(),100);};void load();
 const channel=client.channel('chat-inbox:'+userId).on('postgres_changes',{event:'INSERT',schema:'public',table:'ed_v1_chat_inbox',filter:`recipient_id=eq.${userId}`},refresh).on('postgres_changes',{event:'UPDATE',schema:'public',table:'ed_v1_chat_inbox',filter:`recipient_id=eq.${userId}`},refresh).subscribe(status=>{if(active){setConnected(status==='SUBSCRIBED');if(status==='SUBSCRIBED')refresh();}});
 const focus=()=>{if(document.visibilityState==='visible')refresh();};const fallback=window.setInterval(focus,30000);window.addEventListener('focus',focus);window.addEventListener('event-desk-chat-refresh',refresh);document.addEventListener('visibilitychange',focus);
 return()=>{active=false;clearTimeout(timer);window.clearInterval(fallback);window.removeEventListener('focus',focus);window.removeEventListener('event-desk-chat-refresh',refresh);document.removeEventListener('visibilitychange',focus);void client.removeChannel(channel);};},[client,userId]);
 return <ChatContext.Provider value={{inbox,connected,refresh:()=>window.dispatchEvent(new Event('event-desk-chat-refresh'))}}>{children}</ChatContext.Provider>;
}
export function ChatBadge(){const {inbox}=useChatUpdates();const count=inbox.reduce((n,r)=>n+Number(r.unread_count),0);return count?<b className="chat-unread" aria-label={`${count} unread messages`}>{count>99?'99+':count}</b>:null;}
