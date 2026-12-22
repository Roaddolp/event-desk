export const recoveryPrefix='event-desk-form-v1:';
export function recoveryStorage():Storage{try{return window.sessionStorage;}catch{return {length:0,key:()=>null,getItem:()=>null,setItem:()=>{throw Error('Browser recovery unavailable');},removeItem:()=>{},clear:()=>{}};}}
export function recoveryKey(user:string,project:string,form:string){return recoveryPrefix+encodeURIComponent(user)+':'+encodeURIComponent(project)+':'+encodeURIComponent(form);}
export function readRecovery<T>(storage:Storage,key:string):T|null{try{const item=JSON.parse(storage.getItem(key)??'null');return item?.version===1?item.value as T:null;}catch{return null;}}
export function writeRecovery(storage:Storage,key:string,value:unknown){try{storage.setItem(key,JSON.stringify({version:1,value}));return true;}catch{return false;}}
export function removeRecovery(storage:Storage,key:string){try{storage.removeItem(key);}catch{}}
export function clearUserRecovery(storage:Storage,user:string){try{const prefix=recoveryPrefix+encodeURIComponent(user)+':';for(const key of Object.keys(storage))if(key.startsWith(prefix))storage.removeItem(key);}catch{}}
