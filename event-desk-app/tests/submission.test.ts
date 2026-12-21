import {test} from 'node:test';import assert from 'node:assert/strict';import {PGlite} from '@electric-sql/pglite';import {readFile} from 'node:fs/promises';import {batchIssues,completeDemoEvents,demoBatch} from '../src/domain.ts';
test('submission preview rejects shortages, missing details, duplicate sources and non-drafts',()=>{const events=completeDemoEvents(demoBatch);assert.equal(batchIssues(demoBatch,events).length,0);assert(batchIssues(demoBatch,events.slice(1)).some(s=>s.includes('39/40')));events[0].title=' ';assert(batchIssues(demoBatch,events).some(s=>s.includes('missing title')));events[0].title='Restored';events[0].source_url=events[1].source_url;assert(batchIssues(demoBatch,events).some(s=>s.includes('Duplicate')));events[0].status='submitted';assert(batchIssues(demoBatch,events).some(s=>s.includes('no longer a draft')));});
test('atomic batch RPC: role denial, incompleteness, stale preview, publication and repeat protection',async()=>{
 const db=new PGlite(),enc='11111111-1111-4111-8111-111111111111',sup='22222222-2222-4222-8222-222222222222',other='33333333-3333-4333-8333-333333333333';
 try{await db.exec(`create role anon;create role authenticated;create schema auth;create table auth.users(id uuid primary key);create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;grant usage on schema auth to authenticated;grant execute on function auth.uid() to authenticated;insert into auth.users values('${enc}'),('${sup}'),('${other}');create table public.ed_test_members(user_id uuid primary key references auth.users(id),role text not null);insert into public.ed_test_members values('${enc}','encoder'),('${sup}','supervisor'),('${other}','encoder');alter table public.ed_test_members enable row level security;revoke all on public.ed_test_members from public,anon,authenticated;grant select on public.ed_test_members to authenticated;create policy own_member on public.ed_test_members for select to authenticated using(user_id=auth.uid());delete from public.ed_test_members where user_id='${other}';`);
 for(const f of ['001-dashboard-drafts.sql','002-submit-batch.sql'])await db.exec(await readFile(new URL('../database/'+f,import.meta.url),'utf8'));
 const adoption=await readFile(new URL('../../supabase/migrations/20261221000100_adopt_existing_development_database.sql',import.meta.url),'utf8');
 await db.exec(adoption);
 await db.exec('alter table public.ed_v1_events disable row level security');
 await assert.rejects(()=>db.exec(adoption),/row security is disabled/);
 await db.exec('alter table public.ed_v1_events enable row level security');
 const id=(await db.query<{id:string}>('select id from ed_v1_batches')).rows[0].id;
 await db.exec(`insert into public.ed_test_members values('${other}','encoder');`);
 async function as(uid:string){await db.exec('reset role');await db.query("select set_config('request.jwt.claim.sub',$1,false)",[uid]);await db.exec('set role authenticated');}
 const snapshot=async()=>(await db.query<{id:string;version:number}>('select id,version from ed_v1_events where batch_id=$1 order by id',[id])).rows;
 const submit=(s:unknown)=>db.query<{result:{event_count:number}}> ('select public.ed_v1_submit_batch($1,$2::jsonb) as result',[id,JSON.stringify(s)]);
 await db.exec('set role anon');await assert.rejects(()=>submit([]),/permission denied/);
 await as(sup);await assert.rejects(()=>submit([]),/Only the assigned encoder/);
 await as(other);await assert.rejects(()=>submit([]),/Only the assigned encoder/);
 await as(enc);await assert.rejects(()=>submit([]),/forty total/);
 for(const city of ['Melbourne','Perth','Houston','London','Brisbane','Sydney','Phoenix','Adelaide'])for(let n=0;n<5;n++)await db.query("insert into ed_v1_events(batch_id,created_by,city,source_url,title,description,venue,start_date,end_date,categories) values($1,$2,$3,$4,'Dummy','Fictional event','Example Hall','2027-01-02','2027-01-02',array['Family'])",[id,enc,city,`https://example.com/${city}/${n}`]);
 const saved=await snapshot();await as(sup);assert.equal((await db.query('select * from ed_v1_events')).rows.length,0);
 await as(enc);await db.query("update ed_v1_events set title='' where id=$1",[saved[0].id]);
 const incomplete=await snapshot();await assert.rejects(()=>submit(incomplete),/Complete every event/);assert.equal((await db.query("select * from ed_v1_events where status='submitted'")).rows.length,0);
 await db.query("update ed_v1_events set title='Complete dummy' where id=$1",[saved[0].id]);const current=await snapshot();await assert.rejects(()=>submit(saved),/changed since preview/);
 await assert.rejects(()=>submit(current.slice(1)),/Refresh and review/);
 await assert.rejects(()=>submit(current.map(()=>current[0])),/Refresh and review/);
 await assert.rejects(()=>db.query("update ed_v1_batches set submitted_at=now() where id=$1",[id]),/permission denied/);
 const result=await submit(current);assert.equal(result.rows[0].result.event_count,40);
 assert.equal((await db.query("select id from ed_v1_events where status='submitted'")).rows.length,40);
 await assert.rejects(()=>submit(current),/already submitted/);
 assert.equal((await db.query("update ed_v1_events set title='changed' where id=$1 returning id",[current[0].id])).rows.length,0);
 await assert.rejects(()=>db.query("insert into ed_v1_events(batch_id,created_by,city,source_url) values($1,$2,'Melbourne','https://example.com/after')",[id,enc]),/already submitted/);
 await as(sup);const visible=(await db.query<{id:string}>('select id from ed_v1_events order by id')).rows;assert.deepEqual(visible.map(e=>e.id),current.map(e=>e.id));
 assert((await db.query('select submitted_at,submitted_by from ed_v1_batches where id=$1',[id])).rows[0]);
 }finally{await db.close();}
});
