type Bounds={top:number;bottom:number;height:number};
// A message must be visible in both its scroll pane and the browser viewport.
export function messageVisible(message:Bounds,pane:Bounds,viewportHeight:number){
 const visible=Math.min(pane.bottom,message.bottom,viewportHeight)-Math.max(pane.top,message.top,0);
 return message.height>0&&pane.height>0&&visible>=Math.min(message.height,pane.height)*0.6;
}
