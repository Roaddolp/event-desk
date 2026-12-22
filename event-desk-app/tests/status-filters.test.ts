import {test} from 'node:test';
import assert from 'node:assert/strict';
import {eventMatches,reviewComplete,completeDemoEvents,demoBatch,type EventFilter,type EventRecord} from '../src/domain.ts';
test('event stages partition drafts, awaiting review, returned and approved without mixing publication status',()=>{
 const rows=completeDemoEvents(demoBatch).slice(0,6);
 rows[0].title='';
 rows[2].status='submitted';
 rows[3]={...rows[3],status:'submitted',review_state:'changes_requested'};
 rows[4]={...rows[4],status:'submitted',review_state:'approved'};
 rows[5]={...rows[5],status:'submitted',review_state:'approved'};
 const published=new Set([rows[5].id,rows[5].id]);
 const count=(filter:EventFilter)=>rows.filter(e=>eventMatches(e,filter,published)).length;
 assert.equal(count('drafts'),2);assert.equal(count('incomplete'),1);assert.equal(count('ready'),1);
 assert.equal(count('awaiting_review'),1);assert.equal(count('changes_requested'),1);assert.equal(count('approved'),2);
 assert.equal(count('drafts')+count('awaiting_review')+count('changes_requested')+count('approved'),rows.length);
 assert.equal(count('missing_facebook'),1);assert.equal(count('facebook_recorded'),1);
 assert.equal(rows.filter(e=>e.city==='Perth'&&eventMatches(e,'approved',published)).length,1);
 assert.equal(eventMatches(rows[0],'missing_facebook',published),false);
});
test('review completion does not claim publication or payment completion',()=>{
 const approved:EventRecord[]=completeDemoEvents(demoBatch).map(e=>({...e,status:'submitted',review_state:'approved'}));
 assert.equal(reviewComplete(approved),true);assert.equal(reviewComplete(approved.slice(1)),false);
 approved[0].review_state='changes_requested';assert.equal(reviewComplete(approved),false);
});
