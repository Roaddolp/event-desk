import type {Batch} from './domain';
export function AssignmentDates({batch}:{batch:Batch}){
 const date=(value:string)=>new Date(value+'T00:00:00').toLocaleDateString('en-GB',{day:'numeric',month:'short',year:'numeric'});
 return <div className="assignment-date-summary"><div><span>Working period</span><strong>{batch.working_start_date&&batch.working_end_date?`${date(batch.working_start_date)} – ${date(batch.working_end_date)}`:'Not scheduled yet'}</strong></div><div><span>Event coverage</span><strong>{date(batch.start_date)} – {date(batch.end_date)}</strong></div></div>;
}
