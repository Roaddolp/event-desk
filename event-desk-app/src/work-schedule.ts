import type {Batch} from './domain';
export type WorkGroup='current'|'upcoming'|'past';
export const WORK_GROUPS:Record<WorkGroup,string>={current:'Current work',upcoming:'Upcoming',past:'Past work'};
export function philippineDate(now=new Date()){return new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Manila',year:'numeric',month:'2-digit',day:'2-digit'}).format(now);}
export function workGroup(batch:Batch,today:string):WorkGroup{
 if(!batch.working_start_date||!batch.working_end_date)return 'upcoming';
 if(batch.working_start_date>today)return 'upcoming';
 return batch.working_end_date<today?'past':'current';
}
export function workSchedule(batches:Batch[],today:string){
 const groups:Record<WorkGroup,Batch[]>={current:[],upcoming:[],past:[]};
 for(const batch of batches)if(!batch.archived_at&&!batch.deletion_started_at)groups[workGroup(batch,today)].push(batch);
 for(const group of Object.keys(groups) as WorkGroup[])groups[group].sort((a,b)=>{
  const unscheduled=group==='upcoming'?Number(!a.working_start_date)-Number(!b.working_start_date):0;
  const dates=group==='past'?(b.working_end_date??'').localeCompare(a.working_end_date??''):(a.working_start_date??'').localeCompare(b.working_start_date??'');
  return unscheduled||dates||a.start_date.localeCompare(b.start_date)||a.id.localeCompare(b.id);
 });
 const preferred=(['current','upcoming','past'] as WorkGroup[]).find(group=>groups[group].length)??'current';
 return {groups,preferred};
}
