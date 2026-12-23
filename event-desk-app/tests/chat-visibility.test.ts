import {test} from 'node:test';
import assert from 'node:assert/strict';
import {messageVisible} from '../src/chat-visibility.ts';
test('read eligibility intersects the message pane and the browser viewport',()=>{
 const pane={top:100,bottom:600,height:500};
 assert(messageVisible({top:200,bottom:300,height:100},pane,800));
 assert(!messageVisible({top:550,bottom:650,height:100},pane,800));
 assert(!messageVisible({top:200,bottom:300,height:100},pane,220));
 assert(!messageVisible({top:900,bottom:1000,height:100},{top:850,bottom:1100,height:250},800));
 assert(messageVisible({top:50,bottom:700,height:650},pane,800));
});
