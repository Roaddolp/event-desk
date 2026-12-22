import type {Batch} from './domain';
import {WORK_GROUPS,type WorkGroup} from './work-schedule';
import './work-schedule.css';
export function WorkScheduleTabs({groups,selected,onChange}:{groups:Record<WorkGroup,Batch[]>;selected:WorkGroup;onChange:(group:WorkGroup)=>void}){
 return <section className="work-schedule" aria-label="Working period categories"><div className="work-schedule-cards">{(['current','upcoming','unscheduled'] as WorkGroup[]).map(group=><button key={group} aria-pressed={selected===group} onClick={()=>onChange(group)}><span>{WORK_GROUPS[group]}</span><strong>{groups[group].length}</strong><small>{group==='current'?'Working period includes today':group==='upcoming'?'Scheduled for a future working period':'Working period not yet assigned'}</small></button>)}</div><div className="work-schedule-footer"><p>Based on working periods · Philippine time. Event coverage stays separate.</p>{groups.past.length>0&&<button aria-pressed={selected==='past'} onClick={()=>onChange('past')}>Past work ({groups.past.length})</button>}</div></section>;
}
