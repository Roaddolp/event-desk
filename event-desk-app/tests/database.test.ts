import {test} from 'node:test';import assert from 'node:assert/strict';import {readFile} from 'node:fs/promises';import {PGlite} from '@electric-sql/pglite';
test('database enforces private drafts, roles, limits, immutable fields and stale-edit guard',async()=>{
 const db=new PGlite(),encoder='11111111-1111-4111-8111-111111111111',supervisor='22222222-2222-4222-8222-222222222222',outsider='33333333-3333-4333-8333-333333333333';
 try{
 await db.exec(`create role anon;create role authenticated;create schema auth;create table auth.users(id uuid primary key);create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;grant usage on schema auth to authenticated;grant execute on function auth.uid() to authenticated;insert into auth.users values('${encoder}'),('${supervisor}'),('${outsider}');create table public.ed_test_members(user_id uuid primary key references auth.users(id),role text not null);insert into public.ed_test_members values('${encoder}','encoder'),('${supervisor}','supervisor');alter table public.ed_test_members enable row level security;revoke all on public.ed_test_members from public,anon,authenticated;grant select on public.ed_test_members to authenticated;create policy own_membership on public.ed_test_members for select to authenticated using(user_id=auth.uid());`);
 await db.exec(await readFile(new URL('../database/001-dashboard-drafts.sql',import.meta.url),'utf8'));
 const batch=(await db.query<{id:string}>('select id from ed_v1_batches')).rows[0].id;
 async function as(uid:string){await db.exec('reset role');await db.query("select set_config('request.jwt.claim.sub',$1,false)",[uid]);await db.exec('set role authenticated');}
 const insert=(url:string,extra='')=>db.query(`insert into ed_v1_events(batch_id,created_by,city,source_url${extra?',start_date':''}) values($1,$2,'Melbourne',$3${extra?',\''+extra+'\'':''}) returning *`,[batch,encoder,url]);
 await db.exec('set role anon');await assert.rejects(()=>db.query('select * from ed_v1_events'),/permission denied/);
 await as(encoder);const first=(await insert('https://example.com/1')).rows[0] as any;assert.equal(first.status,'draft');
 await assert.rejects(()=>insert('https://example.com/1'),/duplicate key/);
 await assert.rejects(()=>insert('https://example.com/outside','2027-01-01'),/within assignment/);
 await assert.rejects(()=>db.query("update ed_v1_events set status='submitted' where id=$1",[first.id]),/permission denied/);
 await assert.rejects(()=>db.query("update ed_test_members set role='supervisor'"),/permission denied/);
 const updated=await db.query<{version:number}>('update ed_v1_events set title=$1 where id=$2 and version=1 returning version',['Updated',first.id]);assert.equal(updated.rows[0].version,2);
 assert.equal((await db.query('update ed_v1_events set title=$1 where id=$2 and version=1 returning id',['Stale',first.id])).rows.length,0);
 for(let i=2;i<=5;i++)await insert('https://example.com/'+i);
 await assert.rejects(()=>insert('https://example.com/6'),/five events/);
 await as(supervisor);assert.equal((await db.query('select * from ed_v1_events')).rows.length,0);assert.equal((await db.query('select * from ed_v1_batches')).rows.length,1);
 await assert.rejects(()=>db.query('insert into ed_v1_events(batch_id,created_by,city,source_url) values($1,$2,$3,$4)',[batch,supervisor,'Perth','https://example.org/probe']),/owner must match/);
 await assert.rejects(()=>db.query('insert into ed_v1_events(batch_id,created_by,city,source_url) values($1,$2,$3,$4)',[batch,encoder,'Perth','https://example.org/forged-owner']),/row-level security/);
 assert.equal((await db.query('update ed_v1_events set title=$1 where id=$2 returning id',['Wrong',first.id])).rows.length,0);
 await db.exec('reset role');await db.query("update ed_v1_events set status='submitted' where id=$1",[first.id]);
 await as(supervisor);const visible=await db.query<{id:string}>('select id from ed_v1_events');assert.deepEqual(visible.rows.map(r=>r.id),[first.id]);
 await as(outsider);assert.equal((await db.query('select * from ed_v1_events')).rows.length,0);assert.equal((await db.query('select * from ed_v1_batches')).rows.length,0);
 await as(encoder);assert.equal((await db.query('update ed_v1_events set title=$1 where id=$2 returning id',['Edit submitted',first.id])).rows.length,0);
 }finally{await db.close();}
});
