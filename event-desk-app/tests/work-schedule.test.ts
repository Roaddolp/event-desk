import {test} from 'node:test';
import assert from 'node:assert/strict';
import {workSchedule,workGroup,philippineDate} from '../src/work-schedule.ts';
import {demoBatch,type Batch} from '../src/domain.ts';
const batch=(id:string,start:string|null,end:string|null,coverage='2027-02-01'):Batch=>({...demoBatch,id,start_date:coverage,working_start_date:start,working_end_date:end});
test('working period classification uses inclusive Philippine dates, independent of event coverage',()=>{
 assert.equal(philippineDate(new Date('2026-12-21T16:00:00Z')),'2026-12-22');
 assert.equal(philippineDate(new Date('2026-12-21T15:59:59Z')),'2026-12-21');
 assert.equal(workGroup(batch('a','2026-12-22','2026-12-27'),'2026-12-22'),'current');
 assert.equal(workGroup(batch('a','2026-12-22','2026-12-27'),'2026-12-27'),'current');
 assert.equal(workGroup(batch('a','2026-12-22','2026-12-27'),'2026-12-28'),'past');
 assert.equal(workGroup(batch('a','2026-12-28','2027-01-03'),'2026-12-22'),'upcoming');
 assert.equal(workGroup(batch('a',null,null),'2026-12-22'),'upcoming');
});
test('default prefers current work, then nearest upcoming, unscheduled and past; archives excluded',()=>{
 const rows=[batch('future2','2027-01-04','2027-01-10'),batch('future1','2026-12-28','2027-01-03'),batch('unscheduled',null,null),batch('current','2026-12-21','2026-12-27'),{...batch('archive','2026-12-21','2026-12-27'),archived_at:'2026-12-20'},batch('past','2026-12-14','2026-12-20')];
 let plan=workSchedule(rows,'2026-12-22');assert.equal(plan.preferred,'current');assert.equal(plan.groups.current.length,1);assert.equal(plan.groups.upcoming[0].id,'future1');assert.equal(plan.groups.upcoming.length,3);assert.equal(plan.groups.upcoming[2].id,'unscheduled');
 plan=workSchedule(rows.filter(b=>b.id!=='current'),'2026-12-22');assert.equal(plan.preferred,'upcoming');
 plan=workSchedule(rows.filter(b=>!b.id.startsWith('future')&&b.id!=='current'),'2026-12-22');assert.equal(plan.preferred,'upcoming');assert.equal(plan.groups.upcoming[0].id,'unscheduled');
 assert.equal(workSchedule([rows[5]],'2026-12-22').preferred,'past');
 assert.equal(workSchedule([],'2026-12-22').groups.current.length,0);
});
