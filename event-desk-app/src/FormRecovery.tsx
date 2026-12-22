import {createContext,useContext,useState,type Dispatch,type SetStateAction} from 'react';
import {recoveryStorage,readRecovery,recoveryKey,removeRecovery,writeRecovery} from './form-recovery-store';
export const FormRecoveryContext=createContext({user:'demo',project:'demo'});
export function useRecoveredField<T>(form:string,field:string,initial:T){
 const scope=useContext(FormRecoveryContext),key=recoveryKey(scope.user,scope.project,form+':'+field);
 const [value,setValue]=useState<T>(()=>{const saved=readRecovery<T>(recoveryStorage(),key);return saved!==null&&(typeof saved===typeof initial||(initial===null&&typeof saved==='string'))?saved:initial;});
 const [restored]=useState(()=>readRecovery(recoveryStorage(),key)!==null);
 const set:Dispatch<SetStateAction<T>>=next=>setValue(prior=>{const value=typeof next==='function'?(next as (p:T)=>T)(prior):next;writeRecovery(recoveryStorage(),key,value);return value;});
 const hydrate=(value:T)=>{if(readRecovery(recoveryStorage(),key)===null)setValue(value);};
 return [value,set,hydrate,restored] as const;
}
export function useClearForm(form:string){const scope=useContext(FormRecoveryContext);return ()=>{try{const prefix=recoveryKey(scope.user,scope.project,form+':');for(const key of Object.keys(recoveryStorage()))if(key.startsWith(prefix))removeRecovery(recoveryStorage(),key);}catch{}};}
export function RecoveryNote(){return <p className="recovery-note">Unsaved text can be recovered in this browser tab after reload. Use Save to confirm changes. Files must be selected again.</p>;}
