// Session confirmation/token renewal is not a workspace identity change.
export class SessionGate{
 userId:string|null|undefined=undefined;
 update(event:string,userId:string|null):'ignore'|'load'|'clear'{
  if(event==='SIGNED_OUT'||(event==='INITIAL_SESSION'&&!userId)){
   if(this.userId===null)return 'ignore';
   this.userId=null;return 'clear';
  }
  if(!userId||userId===this.userId)return 'ignore';
  this.userId=userId;return 'load';
 }
 accepts(userId:string){return !!this.userId&&this.userId===userId;}
}
